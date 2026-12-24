// Discrete Maxwell adjoint reciprocity optimizer for 13-element phased array.

///|
const OPT_IDLE : Int32 = 0

///|
const OPT_RUNNING : Int32 = 1

///|
const OPT_DONE : Int32 = 2

///|
const OPT_FAILED : Int32 = 3

///|
const OPT_SCALE : Double = 0.01

///|
const OPT_MIN_COUPLING : Double = 1.0e-8

///|
const PI : Double = 3.141592653589793

///|
fn wrap_pi(angle : Double) -> Double {
  let two_pi = 6.283185307179586
  let mut x = angle
  while x > PI {
    x -= two_pi
  }
  while x < -PI {
    x += two_pi
  }
  x
}

///|
priv struct AdjointOpt {
  grid : @fd.Grid
  cx : Array[Int32]
  cy : Array[Int32]
  wc : Array[Double]
  ws : Array[Double]
  tx : Array[(Int32, Int32)]
  omega : Double
  win_len : Int32
  mut wait_left : Int32
  mut ticks : Int32
  mut win_step : Int32
  mut windows : Int32
  mut ports : @fd.Ports?
  prev_re : FixedArray[Double]
  prev_im : FixedArray[Double]
}

///|
fn adjoint_new(
  src : @fd.Grid,
  omega : Double,
  pitch : Int32,
  win_len : Int32,
  target_deg : Double,
) -> AdjointOpt {
  let g = try! @fd.Grid::new(WIDTH, HEIGHT, DT, 14)
  for y in (NTFF_B + 2)..<=(NTFF_T - 2) {
    for x in (NTFF_L + 2)..<=(NTFF_R - 2) {
      let n = try! src.index_at(x, y)
      if n == 0.0 {
        try! g.medium(x, y, 1.0, pec=true)
      } else if n != 1.0 {
        try! g.medium(x, y, n * n)
      }
    }
  }
  let theta = -(target_deg * RAD)
  let kx = omega * @math.cos(theta)
  let ky = omega * @math.sin(theta)
  let cx : Array[Int32] = []
  let cy : Array[Int32] = []
  let wc : Array[Double] = []
  let ws : Array[Double] = []
  let push_pair = fn(ix : Int32, iy : Int32, ox : Int32, oy : Int32) {
    let ai = kx * ix.to_double() + ky * iy.to_double()
    let ao = kx * ox.to_double() + ky * oy.to_double()
    cx.push(ox)
    cy.push(oy)
    wc.push(OPT_SCALE * @math.cos(ai))
    ws.push(OPT_SCALE * @math.sin(ai))
    cx.push(ix)
    cy.push(iy)
    wc.push(-OPT_SCALE * @math.cos(ao))
    ws.push(-OPT_SCALE * @math.sin(ao))
  }
  for y in NTFF_B..<=NTFF_T {
    push_pair(NTFF_L, y, NTFF_L - 1, y)
    push_pair(NTFF_R, y, NTFF_R + 1, y)
  }
  for x in NTFF_L..<=NTFF_R {
    push_pair(x, NTFF_B, x, NTFF_B - 1)
    push_pair(x, NTFF_T, x, NTFF_T + 1)
  }
  let tx : Array[(Int32, Int32)] = []
  for j in 0..<13 {
    tx.push((64, 120 - (j - 6) * pitch))
  }
  {
    grid: g,
    cx,
    cy,
    wc,
    ws,
    tx,
    omega,
    win_len,
    wait_left: NTFF_WAIT,
    ticks: 0,
    win_step: 0,
    windows: 0,
    ports: None,
    prev_re: FixedArray::make(13, 0.0),
    prev_im: FixedArray::make(13, 0.0),
  }
}

///|
fn ArrayMeas::reset_opt(self : ArrayMeas) -> Unit {
  self.opt = None
  self.opt_state = OPT_IDLE
  self.opt_pred_gain_db = 0.0
  self.opt_drift = 1.0
  self.opt_steps_used = 0
  self.opt_coupling = 0.0
  self.before_ready = false
  self.before_tick = 0
  self.before_mags.fill(0.0)
}

///|
#export_name("opt_start")
pub fn opt_start(target : Double) -> Int32 {
  guard lab.scene == 0 && lab.array is Some(am) && target.is_finite() else {
    return 0
  }
  if am.live.status == STATUS_INVALID_BOUNDARY ||
    am.live.status == STATUS_INVALID_SOURCE {
    return 0
  }
  let clamped = if target < -180.0 {
    -180.0
  } else if target > 180.0 {
    180.0
  } else {
    target
  }
  if am.live.status == STATUS_READY {
    for i in 0..<NTFF_ANGLES {
      am.before_mags[i] = am.live.mags[i]
    }
    am.before_ready = true
    am.before_tick = am.live.ready_tick
  } else {
    am.before_ready = false
    am.before_tick = 0
    am.before_mags.fill(0.0)
  }
  let win_len = ntff_window_steps(lab.wavelength)
  am.opt = Some(adjoint_new(lab.grid, lab.k, lab.pitch, win_len, clamped))
  am.opt_state = OPT_RUNNING
  am.opt_target = clamped
  am.opt_pred_gain_db = 0.0
  am.opt_drift = 1.0
  am.opt_steps_used = 0
  am.opt_coupling = 0.0
  1
}

///|
#export_name("opt_step")
pub fn opt_step(steps : Int32) -> Int32 {
  guard lab.scene == 0 &&
    lab.array is Some(am) &&
    am.opt is Some(o) &&
    am.opt_state == OPT_RUNNING else {
    return 0
  }
  let n_steps = if steps < 0 { 0 } else { steps }
  for _ in 0..<n_steps {
    let n = o.ticks
    let t = n.to_double() * DT
    let ramp = if t < 30.0 { 0.5 - 0.5 * @math.cos(t * PI / 30.0) } else { 1.0 }
    let st = ramp * @math.sin(o.omega * t)
    let ct = ramp * @math.cos(o.omega * t)
    for q in 0..<o.cx.length() {
      drive(o.grid, o.cx[q], o.cy[q], st * o.wc[q] + ct * o.ws[q])
    }
    o.grid.step()
    o.ticks = n + 1
    am.opt_steps_used = o.ticks
    if o.wait_left > 0 {
      o.wait_left -= 1
      if o.wait_left == 0 {
        o.ports = Some(try! @fd.Ports::new(o.grid, o.tx, o.omega))
        o.win_step = 0
      }
      continue
    }
    guard o.ports is Some(p) else { continue }
    p.record()
    o.win_step += 1
    if o.win_step < o.win_len {
      continue
    }
    let inv = 1.0 / o.win_len.to_double()
    let psi = o.omega * DT * o.win_len.to_double()
    let rot_c = @math.cos(psi)
    let rot_s = -@math.sin(psi)
    let cur_re = FixedArray::make(13, 0.0)
    let cur_im = FixedArray::make(13, 0.0)
    let mut sum_mag = 0.0
    let mut norm_sq = 0.0
    let mut diff_sq = 0.0
    for j in 0..<13 {
      let ph = try! p.read(j)
      let re = (ph.re * rot_c - ph.im * rot_s) * inv
      let im = (ph.re * rot_s + ph.im * rot_c) * inv
      cur_re[j] = re
      cur_im[j] = im
      sum_mag += (re * re + im * im).sqrt()
      if o.windows > 0 {
        let dr = re - o.prev_re[j]
        let di = im - o.prev_im[j]
        diff_sq += dr * dr + di * di
        norm_sq += re * re + im * im
      }
      o.prev_re[j] = re
      o.prev_im[j] = im
    }
    o.windows += 1
    am.opt_coupling = sum_mag
    if o.windows >= 2 {
      let drift = if norm_sq > 1.0e-30 {
        (diff_sq / norm_sq).sqrt()
      } else {
        1.0
      }
      am.opt_drift = drift
      if !sum_mag.is_finite() || sum_mag < OPT_MIN_COUPLING {
        if o.windows >= 3 {
          am.opt = None
          am.opt_state = OPT_FAILED
          return OPT_FAILED
        }
      } else if drift <= NTFF_DRIFT_TOL {
        let mut pred_re = 0.0
        let mut pred_im = 0.0
        for j in 0..<13 {
          let p_cur = lab.elem_phase[j]
          let c = @math.cos(p_cur)
          let s = @math.sin(p_cur)
          pred_re += cur_re[j] * c + cur_im[j] * s
          pred_im += -cur_re[j] * s + cur_im[j] * c
        }
        let cur_mag = (pred_re * pred_re + pred_im * pred_im).sqrt()
        am.opt_pred_gain_db = if cur_mag > 1.0e-20 {
          20.0 * @math.log10(sum_mag / cur_mag)
        } else {
          0.0
        }
        let base = @math.atan2(cur_im[6], cur_re[6])
        for j in 0..<13 {
          lab.elem_phase[j] = wrap_pi(@math.atan2(cur_im[j], cur_re[j]) - base)
        }
        lab.custom_phases = true
        let (st_now, obs_now) = inspect_array_grid(lab.grid, lab.pitch)
        am.has_obstacle = obs_now
        am.epoch += 1
        am.live.reset(lab.k, o.win_len, st_now)
        am.opt = None
        am.opt_state = OPT_DONE
        return OPT_DONE
      } else if o.windows >= NTFF_MAX_WINDOWS {
        am.opt = None
        am.opt_state = OPT_FAILED
        return OPT_FAILED
      }
    }
    o.ports = Some(try! @fd.Ports::new(o.grid, o.tx, o.omega))
    o.win_step = 0
  }
  OPT_RUNNING
}

///|
#export_name("opt_info")
pub fn opt_info(slot : Int32) -> Double {
  guard lab.scene == 0 && lab.array is Some(am) else { return 0.0 }
  match slot {
    0 => am.opt_state.to_double()
    1 => if lab.custom_phases { 1.0 } else { 0.0 }
    2 => if am.before_ready { 1.0 } else { 0.0 }
    3 => am.before_tick.to_double()
    4 => am.opt_target
    5 => am.opt_pred_gain_db
    6 =>
      if am.opt_state == OPT_DONE {
        1.0
      } else if am.opt is Some(o) {
        let total = (NTFF_WAIT + 2 * o.win_len).to_double()
        let p = o.ticks.to_double() / total
        if p > 0.99 {
          0.99
        } else {
          p
        }
      } else {
        0.0
      }
    7 => am.opt_drift
    8 => am.opt_steps_used.to_double()
    9 => am.opt_coupling
    _ => 0.0
  }
}

///|
#export_name("ntff_before")
pub fn ntff_before(deg : Int32) -> Double {
  guard lab.scene == 0 &&
    lab.array is Some(am) &&
    am.before_ready &&
    deg >= -180 &&
    deg <= 180 else {
    return 0.0
  }
  am.before_mags[deg + 180]
}

///|
#export_name("elem_phase")
pub fn elem_phase(j : Int32) -> Double {
  if j < 0 || j >= 13 {
    return 0.0
  }
  wrap_pi(lab.elem_phase[j]) / RAD
}
