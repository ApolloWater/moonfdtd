///|
const SCAT_PI : Double = 3.141592653589793

///|
const SCAT_CL : Int32 = 28

///|
const SCAT_CR : Int32 = 307

///|
const SCAT_CB : Int32 = 22

///|
const SCAT_CT : Int32 = 217

///|
const SCAT_TL : Int32 = 56

///|
const SCAT_TR : Int32 = 279

///|
const SCAT_TB : Int32 = 38

///|
const SCAT_TT : Int32 = 201

///|
const SCAT_CX : Int32 = 168

///|
const SCAT_CY : Int32 = 120

///|
const SCAT_R : Int32 = 16

///|
const SCAT_WAIT : Int32 = 520

///|
const SCAT_MAX_WINDOWS : Int32 = 10

///|
const SCAT_DRIFT_TOL : Double = 0.015

///|
const SCAT_SILENT : Double = 1.0e-3

///|
const SCAT_SETTLING : Int32 = 0

///|
const SCAT_SAMPLING : Int32 = 1

///|
const SCAT_READY : Int32 = 2

///|
const SCAT_BAD_RIM : Int32 = 3

///|
const SCAT_BAD_TFSF : Int32 = 4

///|
const SCAT_UNCONVERGED : Int32 = 5

///|
priv struct ScatterMeas {
  plane : @fd.Plane
  angle_deg : Double
  omega : Double
  cyl_index : Double
  mut status : Int32
  mut custom_geom : Bool
  mut contour : @fd.Contour
  win_len : Int32
  mut wait_left : Int32
  mut win_step : Int32
  mut win_count : Int32
  mut ready_step : Int32
  mut drift : Double
  mut prev_peak : Double
  prev_re : FixedArray[Double]
  prev_im : FixedArray[Double]
  live_rcs : FixedArray[Double]
  mut peak_rcs : Double
  mut fwd_rcs : Double
  mut back_rcs : Double
}

///|
fn is_vac(g : @fd.Grid, x : Int32, y : Int32) -> Bool {
  (try! g.index_at(x, y)) == 1.0
}

///|
fn check_scatter_geometry(g : @fd.Grid) -> Int32 {
  for y in SCAT_CB..<=SCAT_CT {
    if !is_vac(g, SCAT_CL - 1, y) ||
      !is_vac(g, SCAT_CL, y) ||
      !is_vac(g, SCAT_CR, y) ||
      !is_vac(g, SCAT_CR + 1, y) {
      return SCAT_BAD_RIM
    }
  }
  for x in SCAT_CL..<=SCAT_CR {
    if !is_vac(g, x, SCAT_CB - 1) ||
      !is_vac(g, x, SCAT_CB) ||
      !is_vac(g, x, SCAT_CT) ||
      !is_vac(g, x, SCAT_CT + 1) {
      return SCAT_BAD_RIM
    }
  }
  for y in (SCAT_TB - 1)..<=(SCAT_TT + 1) {
    if !is_vac(g, SCAT_TL - 1, y) ||
      !is_vac(g, SCAT_TL, y) ||
      !is_vac(g, SCAT_TR, y) ||
      !is_vac(g, SCAT_TR + 1, y) {
      return SCAT_BAD_TFSF
    }
  }
  for x in (SCAT_TL - 1)..<=(SCAT_TR + 1) {
    if !is_vac(g, x, SCAT_TB - 1) ||
      !is_vac(g, x, SCAT_TB) ||
      !is_vac(g, x, SCAT_TT) ||
      !is_vac(g, x, SCAT_TT + 1) {
      return SCAT_BAD_TFSF
    }
  }
  0
}

///|
fn scatter_new(
  g : @fd.Grid,
  angle_deg : Double,
  wavelength : Double,
  cyl_index : Double,
) -> ScatterMeas {
  let freq = 1.0 / wavelength
  let omega = 2.0 * SCAT_PI * freq
  let plane = try! @fd.Plane::oblique(
    g,
    SCAT_TL,
    SCAT_TR,
    SCAT_TB,
    SCAT_TT,
    -(angle_deg * RAD),
    freq~,
  )
  let contour = try! @fd.Contour::new(
    g,
    SCAT_CL,
    SCAT_CR,
    SCAT_CB,
    SCAT_CT,
    omega,
  )
  let bad = check_scatter_geometry(g)
  {
    plane,
    angle_deg,
    omega,
    cyl_index,
    status: if bad != 0 {
      bad
    } else {
      SCAT_SETTLING
    },
    custom_geom: false,
    contour,
    win_len: ntff_window_steps(wavelength),
    wait_left: SCAT_WAIT,
    win_step: 0,
    win_count: 0,
    ready_step: 0,
    drift: 1.0,
    prev_peak: 0.0,
    prev_re: FixedArray::make(NTFF_COARSE, 0.0),
    prev_im: FixedArray::make(NTFF_COARSE, 0.0),
    live_rcs: FixedArray::make(NTFF_ANGLES, 0.0),
    peak_rcs: 0.0,
    fwd_rcs: 0.0,
    back_rcs: 0.0,
  }
}

///|
fn ScatterMeas::reset_window(self : ScatterMeas, g : @fd.Grid) -> Unit {
  self.live_rcs.fill(0.0)
  self.prev_re.fill(0.0)
  self.prev_im.fill(0.0)
  self.peak_rcs = 0.0
  self.fwd_rcs = 0.0
  self.back_rcs = 0.0
  self.win_step = 0
  self.win_count = 0
  self.ready_step = 0
  self.drift = 1.0
  self.prev_peak = 0.0
  self.wait_left = SCAT_WAIT
  self.contour = try! @fd.Contour::new(
    g,
    SCAT_CL,
    SCAT_CR,
    SCAT_CB,
    SCAT_CT,
    self.omega,
  )
  let bad = check_scatter_geometry(g)
  self.status = if bad != 0 { bad } else { SCAT_SETTLING }
}

///|
fn ScatterMeas::on_paint(self : ScatterMeas, g : @fd.Grid) -> Unit {
  self.custom_geom = true
  self.reset_window(g)
}

///|
fn ScatterMeas::step(
  self : ScatterMeas,
  g : @fd.Grid,
  tick : Int32,
  ramp : Double,
) -> Unit {
  let drive = ramp * @math.sin(self.omega * tick.to_double() * DT)
  try! self.plane.step(drive)
  if self.status == SCAT_BAD_RIM || self.status == SCAT_BAD_TFSF {
    return
  }
  if self.status == SCAT_SETTLING {
    self.wait_left -= 1
    if self.wait_left <= 0 {
      self.contour = try! @fd.Contour::new(
        g,
        SCAT_CL,
        SCAT_CR,
        SCAT_CB,
        SCAT_CT,
        self.omega,
      )
      self.win_step = 0
      self.status = SCAT_SAMPLING
    }
    return
  }
  if self.status != SCAT_SAMPLING {
    return
  }
  self.contour.record()
  self.win_step += 1
  if self.win_step < self.win_len {
    return
  }
  let scale = (2.0 * SCAT_PI).sqrt() * self.win_len.to_double()
  let mut cur_peak = 0.0
  let mut diff_sq = 0.0
  let mut norm_sq = 0.0
  let cur_re = FixedArray::make(NTFF_COARSE, 0.0)
  let cur_im = FixedArray::make(NTFF_COARSE, 0.0)
  for i in 0..<NTFF_COARSE {
    let deg = (-180 + i * 5).to_double()
    let ph = try! self.contour.far(-(deg * RAD))
    let re = ph.re / scale
    let im = ph.im / scale
    cur_re[i] = re
    cur_im[i] = im
    let m2 = re * re + im * im
    let m = m2.sqrt()
    if m > cur_peak {
      cur_peak = m
    }
    norm_sq += m2
    if self.win_count > 0 {
      let dr = re - self.prev_re[i]
      let di = im - self.prev_im[i]
      diff_sq += dr * dr + di * di
    }
  }
  if self.win_count > 0 {
    let silent = cur_peak < SCAT_SILENT && self.prev_peak < SCAT_SILENT
    let drift = if norm_sq > 0.0 { (diff_sq / norm_sq).sqrt() } else { 0.0 }
    self.drift = if silent { 0.0 } else { drift }
    if silent || drift <= SCAT_DRIFT_TOL {
      let mut pk = 0.0
      for i in 0..<NTFF_ANGLES {
        let deg = (-180 + i).to_double()
        let v = (try! self.contour.far(-(deg * RAD))).magnitude() / scale
        self.live_rcs[i] = v
        if v > pk {
          pk = v
        }
      }
      self.peak_rcs = pk
      self.fwd_rcs = (try! self.contour.far(-(self.angle_deg * RAD))).magnitude() /
        scale
      self.back_rcs = (try! self.contour.far(-((self.angle_deg + 180.0) * RAD))).magnitude() /
        scale
      self.ready_step = tick + 1
      self.status = SCAT_READY
      return
    }
  }
  self.prev_peak = cur_peak
  for i in 0..<NTFF_COARSE {
    self.prev_re[i] = cur_re[i]
    self.prev_im[i] = cur_im[i]
  }
  self.win_count += 1
  if self.win_count >= SCAT_MAX_WINDOWS {
    self.status = SCAT_UNCONVERGED
    return
  }
  self.contour = try! @fd.Contour::new(
    g,
    SCAT_CL,
    SCAT_CR,
    SCAT_CB,
    SCAT_CT,
    self.omega,
  )
  self.win_step = 0
}

///|
#export_name("scat_status")
pub fn scat_status() -> Int32 {
  match lab.scatter {
    Some(sc) => sc.status
    None => -1
  }
}

///|
#export_name("scat_rcs")
pub fn scat_rcs(deg : Int32) -> Double {
  match lab.scatter {
    Some(sc) => {
      if sc.status != SCAT_READY || deg < -180 || deg > 180 {
        return 0.0
      }
      sc.live_rcs[deg + 180]
    }
    None => 0.0
  }
}

///|
#export_name("scat_info")
pub fn scat_info(idx : Int32) -> Double {
  match lab.scatter {
    Some(sc) =>
      match idx {
        0 => sc.status.to_double()
        1 => sc.peak_rcs
        2 => sc.fwd_rcs
        3 => sc.back_rcs
        4 => sc.ready_step.to_double()
        5 => sc.win_len.to_double()
        6 => sc.win_step.to_double()
        7 => sc.win_count.to_double()
        8 => sc.drift
        9 => if sc.custom_geom { 1.0 } else { 0.0 }
        10 => sc.angle_deg
        11 => sc.cyl_index
        12 => SCAT_CL.to_double()
        13 => SCAT_CR.to_double()
        14 => SCAT_CB.to_double()
        15 => SCAT_CT.to_double()
        16 => SCAT_TL.to_double()
        17 => SCAT_TR.to_double()
        18 => SCAT_TB.to_double()
        19 => SCAT_TT.to_double()
        _ => 0.0
      }
    None => 0.0
  }
}
