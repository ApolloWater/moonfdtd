// Live closed-contour NTFF measurement for the phased-array experiment.

///|
const NTFF_L : Int32 = 24

///|
const NTFF_R : Int32 = 311

///|
const NTFF_B : Int32 = 19

///|
const NTFF_T : Int32 = 221

///|
const NTFF_ANGLES : Int32 = 361

///|
const NTFF_COARSE : Int32 = 72

///|
const NTFF_WAIT : Int32 = 480

///|
const NTFF_MAX_WINDOWS : Int32 = 18

///|
const NTFF_DRIFT_TOL : Double = 0.015

///|
const NTFF_FLUX_TOL : Double = 0.025

///|
const NTFF_MIN_PEAK : Double = 1.0e-5

///|
const NTFF_MIN_FLUX : Double = 1.0e-8

///|
const STATUS_SETTLING : Int32 = 0

///|
const STATUS_SAMPLING : Int32 = 1

///|
const STATUS_READY : Int32 = 2

///|
const STATUS_INVALID_BOUNDARY : Int32 = 3

///|
const STATUS_INVALID_SOURCE : Int32 = 4

///|
const STATUS_LOW_SIGNAL : Int32 = 5

///|
const STATUS_UNCONVERGED : Int32 = 6

///|
fn ntff_window_steps(wavelength : Double) -> Int32 {
  let rounded = (wavelength + 0.5).to_int()
  if (wavelength - rounded.to_double()).abs() < 1.0e-9 && rounded >= 1 {
    let unit = if rounded % 3 == 0 { rounded / 3 * 5 } else { rounded * 5 }
    let mut len = unit
    while len < 80 {
      len += unit
    }
    return len
  }
  let period = wavelength / DT
  let mut cycles = 3.0
  while cycles * period < 80.0 {
    cycles += 1.0
  }
  (cycles * period + 0.5).to_int()
}

///|
fn inspect_array_grid(g : @fd.Grid, pitch : Int32) -> (Int32, Bool) {
  let mut has_obstacle = false
  let rim = g.pml
  for y in rim..<(HEIGHT - rim) {
    for x in rim..<(WIDTH - rim) {
      let inside = x >= NTFF_L + 2 &&
        x <= NTFF_R - 2 &&
        y >= NTFF_B + 2 &&
        y <= NTFF_T - 2
      let n = try! g.index_at(x, y)
      if n != 1.0 {
        if !inside {
          return (STATUS_INVALID_BOUNDARY, true)
        }
        has_obstacle = true
      }
    }
  }
  for j in 0..<13 {
    let sy = 120 - (j - 6) * pitch
    let n = try! g.index_at(64, sy)
    if n != 1.0 {
      return (STATUS_INVALID_SOURCE, has_obstacle)
    }
  }
  (STATUS_SETTLING, has_obstacle)
}

///|
fn contour_flux(g : @fd.Grid) -> Double {
  let mut sum = 0.0
  for y in NTFF_B..<=NTFF_T {
    sum += (try! g.probe(NTFF_R, y)).sx - (try! g.probe(NTFF_L, y)).sx
  }
  for x in NTFF_L..<=NTFF_R {
    sum += (try! g.probe(x, NTFF_T)).sy - (try! g.probe(x, NTFF_B)).sy
  }
  sum
}

///|
priv struct NtffRunner {
  mut contour : @fd.Contour?
  mut omega : Double
  mut win_len : Int32
  mut wait_left : Int32
  mut win_step : Int32
  mut windows : Int32
  mut status : Int32
  mut peak : Double
  mut drift : Double
  mut flux_drift : Double
  mut flux_acc : Double
  mut mean_flux : Double
  mut prev_flux : Double
  mut ready_tick : Int32
  prev_re : FixedArray[Double]
  prev_im : FixedArray[Double]
  mags : FixedArray[Double]
}

///|
fn ntff_runner_new(
  omega : Double,
  win_len : Int32,
  status : Int32,
) -> NtffRunner {
  {
    contour: None,
    omega,
    win_len,
    wait_left: NTFF_WAIT,
    win_step: 0,
    windows: 0,
    status,
    peak: 0.0,
    drift: 1.0,
    flux_drift: 1.0,
    flux_acc: 0.0,
    mean_flux: 0.0,
    prev_flux: 0.0,
    ready_tick: 0,
    prev_re: FixedArray::make(NTFF_COARSE, 0.0),
    prev_im: FixedArray::make(NTFF_COARSE, 0.0),
    mags: FixedArray::make(NTFF_ANGLES, 0.0),
  }
}

///|
fn NtffRunner::reset(
  self : NtffRunner,
  omega : Double,
  win_len : Int32,
  status : Int32,
) -> Unit {
  self.contour = None
  self.omega = omega
  self.win_len = win_len
  self.wait_left = NTFF_WAIT
  self.win_step = 0
  self.windows = 0
  self.status = status
  self.peak = 0.0
  self.drift = 1.0
  self.flux_drift = 1.0
  self.flux_acc = 0.0
  self.mean_flux = 0.0
  self.prev_flux = 0.0
  self.ready_tick = 0
  self.prev_re.fill(0.0)
  self.prev_im.fill(0.0)
  self.mags.fill(0.0)
}

///|
fn NtffRunner::step(self : NtffRunner, g : @fd.Grid, tick : Int32) -> Unit {
  if self.status != STATUS_SETTLING && self.status != STATUS_SAMPLING {
    return
  }
  if self.status == STATUS_SETTLING {
    if self.wait_left > 0 {
      self.wait_left -= 1
    }
    if self.wait_left == 0 {
      self.contour = Some(
        try! @fd.Contour::new(g, NTFF_L, NTFF_R, NTFF_B, NTFF_T, self.omega),
      )
      self.win_step = 0
      self.flux_acc = 0.0
      self.status = STATUS_SAMPLING
    }
    return
  }
  guard self.contour is Some(c) else { return }
  c.record()
  self.flux_acc += contour_flux(g)
  self.win_step += 1
  if self.win_step < self.win_len {
    return
  }
  let inv = 1.0 / self.win_len.to_double()
  let mean_flux = self.flux_acc * inv
  self.mean_flux = mean_flux
  let psi = self.omega * DT * self.win_len.to_double()
  let rot_c = @math.cos(psi)
  let rot_s = -@math.sin(psi)
  let mut cur_peak = 0.0
  let mut norm_sq = 0.0
  let mut diff_sq = 0.0
  for idx in 0..<NTFF_COARSE {
    let deg = (-180 + idx * 5).to_double()
    let p = try! c.far(-(deg * RAD))
    let re = (p.re * rot_c - p.im * rot_s) * inv
    let im = (p.re * rot_s + p.im * rot_c) * inv
    let m = (re * re + im * im).sqrt()
    if m > cur_peak {
      cur_peak = m
    }
    if self.windows > 0 {
      let dr = re - self.prev_re[idx]
      let di = im - self.prev_im[idx]
      diff_sq += dr * dr + di * di
      norm_sq += re * re + im * im
    }
    self.prev_re[idx] = re
    self.prev_im[idx] = im
  }
  self.peak = cur_peak
  self.windows += 1
  if self.windows >= 2 {
    let drift = if norm_sq > 1.0e-30 { (diff_sq / norm_sq).sqrt() } else { 1.0 }
    let fden = if mean_flux.abs() > self.prev_flux.abs() {
      mean_flux.abs()
    } else {
      self.prev_flux.abs()
    }
    let flux_drift = if fden > 1.0e-30 {
      (mean_flux - self.prev_flux).abs() / fden
    } else {
      1.0
    }
    self.drift = drift
    self.flux_drift = flux_drift
    if !cur_peak.is_finite() ||
      !mean_flux.is_finite() ||
      cur_peak < NTFF_MIN_PEAK ||
      mean_flux <= NTFF_MIN_FLUX {
      if self.windows >= 3 {
        self.contour = None
        self.status = STATUS_LOW_SIGNAL
        return
      }
    } else if drift <= NTFF_DRIFT_TOL && flux_drift <= NTFF_FLUX_TOL {
      let mut full_peak = 0.0
      for i in 0..<NTFF_ANGLES {
        let deg = (i - 180).to_double()
        let m = (try! c.far(-(deg * RAD))).magnitude() * inv
        self.mags[i] = m
        if m > full_peak {
          full_peak = m
        }
      }
      self.peak = full_peak
      self.ready_tick = tick
      self.contour = None
      self.status = STATUS_READY
      return
    } else if self.windows >= NTFF_MAX_WINDOWS {
      self.contour = None
      self.status = STATUS_UNCONVERGED
      return
    }
  }
  self.prev_flux = mean_flux
  self.contour = Some(
    try! @fd.Contour::new(g, NTFF_L, NTFF_R, NTFF_B, NTFF_T, self.omega),
  )
  self.win_step = 0
  self.flux_acc = 0.0
}

///|
priv struct ArrayMeas {
  live : NtffRunner
  mut has_obstacle : Bool
  mut epoch : Int32
  ref_mags : FixedArray[Double]
  mut ref_peak : Double
  mut ref_ready : Bool
  mut ref_phase : Double
  mut ref_pitch : Int32
  mut ref_wave : Double
  mut ref_tick : Int32
  mut ref_grid : @fd.Grid?
  mut ref_runner : NtffRunner?
  mut ref_ticks : Int32
  before_mags : FixedArray[Double]
  mut before_ready : Bool
  mut before_tick : Int32
  mut opt : AdjointOpt?
  mut opt_state : Int32
  mut opt_target : Double
  mut opt_pred_gain_db : Double
  mut opt_drift : Double
  mut opt_steps_used : Int32
  mut opt_coupling : Double
}

///|
fn array_new(g : @fd.Grid, omega : Double, wavelength : Double) -> ArrayMeas {
  let (st, obs) = inspect_array_grid(g, lab.pitch)
  let win_len = ntff_window_steps(wavelength)
  {
    live: ntff_runner_new(omega, win_len, st),
    has_obstacle: obs,
    epoch: 1,
    ref_mags: FixedArray::make(NTFF_ANGLES, 0.0),
    ref_peak: 0.0,
    ref_ready: false,
    ref_phase: lab.phase_deg,
    ref_pitch: lab.pitch,
    ref_wave: wavelength,
    ref_tick: 0,
    ref_grid: None,
    ref_runner: None,
    ref_ticks: 0,
    before_mags: FixedArray::make(NTFF_ANGLES, 0.0),
    before_ready: false,
    before_tick: 0,
    opt: None,
    opt_state: OPT_IDLE,
    opt_target: 0.0,
    opt_pred_gain_db: 0.0,
    opt_drift: 1.0,
    opt_steps_used: 0,
    opt_coupling: 0.0,
  }
}

///|
fn ArrayMeas::spawn_ref(
  self : ArrayMeas,
  omega : Double,
  win_len : Int32,
) -> Unit {
  self.ref_grid = Some(try! @fd.Grid::new(WIDTH, HEIGHT, DT, 14))
  self.ref_runner = Some(ntff_runner_new(omega, win_len, STATUS_SETTLING))
  self.ref_ticks = 0
}

///|
fn ArrayMeas::drop_ref(self : ArrayMeas) -> Unit {
  self.ref_grid = None
  self.ref_runner = None
  self.ref_ticks = 0
}

///|
fn ArrayMeas::on_tune(self : ArrayMeas, g : @fd.Grid) -> Unit {
  let (st, obs) = inspect_array_grid(g, lab.pitch)
  let win_len = ntff_window_steps(lab.wavelength)
  self.epoch += 1
  self.has_obstacle = obs
  self.reset_opt()
  self.live.reset(lab.k, win_len, st)
  self.ref_ready = false
  self.ref_peak = 0.0
  self.ref_tick = 0
  self.ref_mags.fill(0.0)
  self.ref_phase = lab.phase_deg
  self.ref_pitch = lab.pitch
  self.ref_wave = lab.wavelength
  if obs && st == STATUS_SETTLING {
    self.spawn_ref(lab.k, win_len)
  } else {
    self.drop_ref()
  }
}

///|
fn ArrayMeas::on_paint(self : ArrayMeas, g : @fd.Grid) -> Unit {
  let (st, obs) = inspect_array_grid(g, lab.pitch)
  let win_len = ntff_window_steps(lab.wavelength)
  self.epoch += 1
  self.has_obstacle = obs
  self.reset_opt()
  self.live.reset(lab.k, win_len, st)
  let ref_matches = self.ref_ready &&
    self.ref_phase == lab.phase_deg &&
    self.ref_pitch == lab.pitch &&
    self.ref_wave == lab.wavelength
  if ref_matches {
    return
  }
  if obs && st == STATUS_SETTLING {
    if self.ref_grid is None {
      self.spawn_ref(lab.k, win_len)
    }
  } else {
    self.drop_ref()
  }
}

///|
fn ArrayMeas::step(self : ArrayMeas, g : @fd.Grid, tick : Int32) -> Unit {
  self.live.step(g, tick)
  if !self.has_obstacle && !self.ref_ready && self.live.status == STATUS_READY {
    for i in 0..<NTFF_ANGLES {
      self.ref_mags[i] = self.live.mags[i]
    }
    self.ref_peak = self.live.peak
    self.ref_ready = true
    self.ref_phase = lab.phase_deg
    self.ref_pitch = lab.pitch
    self.ref_wave = lab.wavelength
    self.ref_tick = tick
    self.drop_ref()
  }
  if self.ref_grid is Some(rg) && self.ref_runner is Some(rr) {
    let n = self.ref_ticks
    let t = n.to_double() * DT
    let ramp = if t < 30.0 {
      0.5 - 0.5 * @math.cos(t * 180.0 * RAD / 30.0)
    } else {
      1.0
    }
    inject_array_uniform(rg, t, ramp, lab.k, lab.phase, lab.pitch)
    rg.step()
    self.ref_ticks = n + 1
    rr.step(rg, self.ref_ticks)
    if rr.status == STATUS_READY {
      for i in 0..<NTFF_ANGLES {
        self.ref_mags[i] = rr.mags[i]
      }
      self.ref_peak = rr.peak
      self.ref_ready = true
      self.ref_phase = lab.phase_deg
      self.ref_pitch = lab.pitch
      self.ref_wave = lab.wavelength
      self.ref_tick = self.ref_ticks
      self.drop_ref()
    } else if rr.status == STATUS_LOW_SIGNAL || rr.status == STATUS_UNCONVERGED {
      self.drop_ref()
    }
  }
}

///|
#export_name("ntff_status")
pub fn ntff_status() -> Int32 {
  guard lab.scene == 0 && lab.array is Some(am) else {
    return STATUS_LOW_SIGNAL
  }
  am.live.status
}

///|
#export_name("ntff_ref_ready")
pub fn ntff_ref_ready() -> Int32 {
  guard lab.scene == 0 && lab.array is Some(am) && am.ref_ready else {
    return 0
  }
  1
}

///|
#export_name("ntff_live")
pub fn ntff_live(deg : Int32) -> Double {
  guard lab.scene == 0 &&
    lab.array is Some(am) &&
    am.live.status == STATUS_READY &&
    deg >= -180 &&
    deg <= 180 else {
    return 0.0
  }
  am.live.mags[deg + 180]
}

///|
#export_name("ntff_ref")
pub fn ntff_ref(deg : Int32) -> Double {
  guard lab.scene == 0 &&
    lab.array is Some(am) &&
    am.ref_ready &&
    deg >= -180 &&
    deg <= 180 else {
    return 0.0
  }
  am.ref_mags[deg + 180]
}

///|
#export_name("ntff_info")
pub fn ntff_info(slot : Int32) -> Double {
  guard lab.scene == 0 && lab.array is Some(am) else { return 0.0 }
  match slot {
    0 => am.live.peak
    1 => am.ref_peak
    2 => am.live.drift
    3 => am.live.flux_drift
    4 => am.live.mean_flux
    5 => am.live.windows.to_double()
    6 => am.live.win_len.to_double()
    7 => am.live.wait_left.to_double()
    8 => am.live.ready_tick.to_double()
    9 => am.ref_tick.to_double()
    10 => if am.has_obstacle { 1.0 } else { 0.0 }
    11 => am.epoch.to_double()
    12 => NTFF_L.to_double()
    13 => NTFF_R.to_double()
    14 => NTFF_B.to_double()
    15 => NTFF_T.to_double()
    16 => am.live.win_step.to_double()
    17 => NTFF_WAIT.to_double()
    _ => 0.0
  }
}
