// Exact discrete Yee transverse modal projection and two-plane wave splitting
// for the double-bend PEC waveguide (wall separation W_g = 28, six tones f = m/360).

///|
const GUIDE_WIN : Int32 = 600

///|
const GUIDE_WIDTH : Int32 = 28

///|
const GUIDE_SETTLING : Int32 = 0

///|
const GUIDE_SAMPLING : Int32 = 1

///|
const GUIDE_READY : Int32 = 2

///|
const GUIDE_INVALID_PORT : Int32 = 3

///|
const GUIDE_LOW_SIGNAL : Int32 = 4

///|
const GUIDE_UNCONVERGED : Int32 = 5

///|
const GUIDE_IN_X : Int32 = 76

///|
const GUIDE_OUT_X : Int32 = 274

///|
const GUIDE_IN_Y0 : Int32 = 160

///|
const GUIDE_OUT_Y0 : Int32 = 52

///|
const GUIDE_WAIT : Int32 = 1200

///|
const GUIDE_MAX_AGE : Int32 = 9600

///|
const GUIDE_DRIFT_TOL : Double = 0.015

///|
const GUIDE_MIN_INC : Double = 1.0e-5

///|
priv struct Guide {
  psi1 : FixedArray[Double]
  psi2 : FixedArray[Double]
  traces : FixedArray[Double]
  fluxes : FixedArray[Double]
  s : FixedArray[Double]
  s11_m2 : FixedArray[Double]
  s21_m2 : FixedArray[Double]
  psum : FixedArray[Double]
  prev : FixedArray[Double]
  mut edited : Int32
  mut status : Int32
  mut windows : Int32
  mut drift : Double
  mut max_power_err : Double
  mut ready_tick : Int32
  mut flux_ratio : Double
  fc1 : Double
  fc2 : Double
}

///|
fn guide_ports_valid(g : @fd.Grid) -> Bool {
  for j in 1..<GUIDE_WIDTH {
    if (try! g.index_at(32, GUIDE_IN_Y0 + j)) != 1.0 {
      return false
    }
  }
  for x in (GUIDE_IN_X - 1)..<=(GUIDE_IN_X + 2) {
    if (try! g.index_at(x, GUIDE_IN_Y0)) != 0.0 ||
      (try! g.index_at(x, GUIDE_IN_Y0 + GUIDE_WIDTH)) != 0.0 {
      return false
    }
    for j in 1..<GUIDE_WIDTH {
      if (try! g.index_at(x, GUIDE_IN_Y0 + j)) != 1.0 {
        return false
      }
    }
  }
  for x in (GUIDE_OUT_X - 1)..<=(GUIDE_OUT_X + 2) {
    if (try! g.index_at(x, GUIDE_OUT_Y0)) != 0.0 ||
      (try! g.index_at(x, GUIDE_OUT_Y0 + GUIDE_WIDTH)) != 0.0 {
      return false
    }
    for j in 1..<GUIDE_WIDTH {
      if (try! g.index_at(x, GUIDE_OUT_Y0 + j)) != 1.0 {
        return false
      }
    }
  }
  true
}

///|
fn guide_new(g : @fd.Grid) -> Guide raise @fd.Invalid {
  // Two right-angle bends with a 28-cell wall separation.
  g.paint(1, 158, Box(184, 33), 1.0, pec=true)
  g.paint(152, 50, Box(33, 141), 1.0, pec=true)
  g.paint(152, 50, Box(183, 33), 1.0, pec=true)
  g.paint(1, 161, Box(181, 27), 1.0)
  g.paint(155, 53, Box(27, 135), 1.0)
  g.paint(155, 53, Box(180, 27), 1.0)
  let psi1 = FixedArray::make(GUIDE_WIDTH, 0.0)
  let psi2 = FixedArray::make(GUIDE_WIDTH, 0.0)
  let norm = (2.0 / GUIDE_WIDTH.to_double()).sqrt()
  for j in 1..<GUIDE_WIDTH {
    let a = PI * j.to_double() / GUIDE_WIDTH.to_double()
    psi1[j] = norm * @math.sin(a)
    psi2[j] = norm * @math.sin(2.0 * a)
  }
  let fc1 = @math.asin(DT * @math.sin(PI / 56.0)) / (PI * DT)
  let fc2 = @math.asin(DT * @math.sin(2.0 * PI / 56.0)) / (PI * DT)
  {
    psi1,
    psi2,
    traces: FixedArray::make(8 * GUIDE_WIN, 0.0),
    fluxes: FixedArray::make(2 * GUIDE_WIN, 0.0),
    s: FixedArray::make(12, 0.0),
    s11_m2: FixedArray::make(6, 0.0),
    s21_m2: FixedArray::make(6, 0.0),
    psum: FixedArray::make(6, 0.0),
    prev: FixedArray::make(24, 0.0),
    edited: 0,
    status: if guide_ports_valid(g) {
      GUIDE_SETTLING
    } else {
      GUIDE_INVALID_PORT
    },
    windows: 0,
    drift: 1.0,
    max_power_err: 0.0,
    ready_tick: 0,
    flux_ratio: 0.0,
    fc1,
    fc2,
  }
}

///|
fn Guide::on_edit(self : Guide, g : @fd.Grid, tick : Int32) -> Unit {
  self.edited = tick
  self.windows = 0
  self.drift = 1.0
  self.max_power_err = 0.0
  self.ready_tick = 0
  self.flux_ratio = 0.0
  self.s.fill(0.0)
  self.s11_m2.fill(0.0)
  self.s21_m2.fill(0.0)
  self.psum.fill(0.0)
  self.prev.fill(0.0)
  self.status = if guide_ports_valid(g) {
    GUIDE_SETTLING
  } else {
    GUIDE_INVALID_PORT
  }
}

///|
fn Guide::inject(self : Guide, g : @fd.Grid, n : Int32, ramp : Double) -> Unit {
  let mut v = 0.0
  let phase_step = (n % GUIDE_WIN).to_double() / GUIDE_WIN.to_double()
  for i in 8..<=13 {
    v += @math.sin(2.0 * PI * i.to_double() * phase_step)
  }
  for j in 1..<GUIDE_WIDTH {
    drive(
      g,
      32,
      GUIDE_IN_Y0 + j,
      v * ramp * 0.043 * self.psi1[j] * 3.7416573867739413,
    )
  }
}

///|
fn Guide::project_plane(
  self : Guide,
  g : @fd.Grid,
  x : Int32,
  y0 : Int32,
) -> (Double, Double) {
  let mut m1 = 0.0
  let mut m2 = 0.0
  for j in 1..<GUIDE_WIDTH {
    let v = try! g.sample(x, y0 + j)
    m1 += v * self.psi1[j]
    m2 += v * self.psi2[j]
  }
  (m1, m2)
}

///|
fn Guide::dft(self : Guide, ch : Int32, m : Int32) -> (Double, Double) {
  let off = ch * GUIDE_WIN
  let mut re = 0.0
  let mut im = 0.0
  let f = 2.0 * PI * m.to_double() / GUIDE_WIN.to_double()
  for k in 0..<GUIDE_WIN {
    let a = f * k.to_double()
    let v = self.traces[off + k]
    re += v * @math.cos(a)
    im -= v * @math.sin(a)
  }
  (re / GUIDE_WIN.to_double(), im / GUIDE_WIN.to_double())
}

///|
fn split_wave(
  v0 : (Double, Double),
  v1 : (Double, Double),
  beta : Double,
) -> (Double, Double) {
  let cb = @math.cos(beta)
  let sb = @math.sin(beta)
  let denom = 2.0 * sb
  // Right-going (+x): a = (e^{+i*beta}*v0 - v1) / (2i*sin(beta))
  let ar = v0.0 * cb - v0.1 * sb - v1.0
  let ai = v0.0 * sb + v0.1 * cb - v1.1
  let a_re = ai / denom
  let a_im = -ar / denom
  // Left-going (-x): b = (v1 - e^{-i*beta}*v0) / (2i*sin(beta))
  let br = v1.0 - (v0.0 * cb + v0.1 * sb)
  let bi = v1.1 - (-v0.0 * sb + v0.1 * cb)
  let b_re = bi / denom
  let b_im = -br / denom
  ((a_re * a_re + a_im * a_im).sqrt(), (b_re * b_re + b_im * b_im).sqrt())
}

///|
fn mode_disp(omega : Double, p : Int32) -> (Bool, Double, Double) {
  let s_t = @math.sin(omega * DT * 0.5)
  let k_t = s_t / DT
  let k_y = @math.sin(p.to_double() * PI / 56.0)
  let rhs = k_t * k_t - k_y * k_y
  if rhs <= 1.0e-12 {
    return (false, 0.0, 0.0)
  }
  let s_x = rhs.sqrt()
  let beta = 2.0 * @math.asin(s_x)
  let adm = DT * s_x / s_t
  (true, beta, adm)
}

///|
fn Guide::record(self : Guide, g : @fd.Grid, n : Int32) -> Unit {
  let slot = n % GUIDE_WIN
  let (in0_1, in0_2) = self.project_plane(g, GUIDE_IN_X, GUIDE_IN_Y0)
  let (in1_1, in1_2) = self.project_plane(g, GUIDE_IN_X + 1, GUIDE_IN_Y0)
  let (out0_1, out0_2) = self.project_plane(g, GUIDE_OUT_X, GUIDE_OUT_Y0)
  let (out1_1, out1_2) = self.project_plane(g, GUIDE_OUT_X + 1, GUIDE_OUT_Y0)
  self.traces[slot] = in0_1
  self.traces[GUIDE_WIN + slot] = in1_1
  self.traces[2 * GUIDE_WIN + slot] = out0_1
  self.traces[3 * GUIDE_WIN + slot] = out1_1
  self.traces[4 * GUIDE_WIN + slot] = in0_2
  self.traces[5 * GUIDE_WIN + slot] = in1_2
  self.traces[6 * GUIDE_WIN + slot] = out0_2
  self.traces[7 * GUIDE_WIN + slot] = out1_2
  let mut fin = 0.0
  let mut fout = 0.0
  for j in 1..<GUIDE_WIDTH {
    fin += (try! g.probe(GUIDE_IN_X, GUIDE_IN_Y0 + j)).sx
    fout += (try! g.probe(GUIDE_OUT_X, GUIDE_OUT_Y0 + j)).sx
  }
  self.fluxes[slot] = fin
  self.fluxes[GUIDE_WIN + slot] = fout
  if self.status == GUIDE_INVALID_PORT ||
    self.status == GUIDE_READY ||
    self.status == GUIDE_LOW_SIGNAL ||
    self.status == GUIDE_UNCONVERGED {
    return
  }
  let age = n - self.edited
  if age < GUIDE_WIN - 1 || age % 60 != 59 {
    return
  }
  let mut flux_in_sum = 0.0
  let mut flux_out_sum = 0.0
  for k in 0..<GUIDE_WIN {
    flux_in_sum += self.fluxes[k]
    flux_out_sum += self.fluxes[GUIDE_WIN + k]
  }
  self.flux_ratio = if flux_in_sum.abs() > 1.0e-12 {
    flux_out_sum / flux_in_sum
  } else {
    0.0
  }
  let mut low = false
  let mut max_p_err = 0.0
  for idx in 0..<6 {
    let m = 8 + idx
    let omega = 2.0 * PI * m.to_double() / 360.0
    let (prop1, b1, y1) = mode_disp(omega, 1)
    if !prop1 {
      low = true
      continue
    }
    let (a1_in, b1_in) = split_wave(self.dft(0, m), self.dft(1, m), b1)
    let (a1_out, _) = split_wave(self.dft(2, m), self.dft(3, m), b1)
    if a1_in < GUIDE_MIN_INC || !a1_in.is_finite() {
      low = true
      self.s[idx] = 0.0
      self.s[idx + 6] = 0.0
      self.s11_m2[idx] = 0.0
      self.s21_m2[idx] = 0.0
      self.psum[idx] = 0.0
      continue
    }
    let r1 = b1_in / a1_in
    let t1 = a1_out / a1_in
    let mut r2 = 0.0
    let mut t2 = 0.0
    let (prop2, b2, y2) = mode_disp(omega, 2)
    if prop2 {
      let scale = (y2 / y1).sqrt()
      let (_, b2_in) = split_wave(self.dft(4, m), self.dft(5, m), b2)
      let (a2_out, _) = split_wave(self.dft(6, m), self.dft(7, m), b2)
      r2 = scale * b2_in / a1_in
      t2 = scale * a2_out / a1_in
    }
    self.s[idx] = r1
    self.s[idx + 6] = t1
    self.s11_m2[idx] = r2
    self.s21_m2[idx] = t2
    let psum = r1 * r1 + t1 * t1 + r2 * r2 + t2 * t2
    self.psum[idx] = psum
    let perr = (psum - 1.0).abs()
    if perr > max_p_err {
      max_p_err = perr
    }
  }
  self.max_power_err = max_p_err
  if age < GUIDE_WAIT {
    self.status = GUIDE_SETTLING
    return
  }
  self.status = GUIDE_SAMPLING
  if age < GUIDE_WAIT + 599 || age % 300 != 299 {
    return
  }
  let mut max_drift = 0.0
  if self.windows > 0 {
    for idx in 0..<6 {
      let d0 = (self.s[idx] - self.prev[idx]).abs()
      let d1 = (self.s[idx + 6] - self.prev[idx + 6]).abs()
      let d2 = (self.s11_m2[idx] - self.prev[idx + 12]).abs()
      let d3 = (self.s21_m2[idx] - self.prev[idx + 18]).abs()
      for d in [d0, d1, d2, d3] {
        if d > max_drift {
          max_drift = d
        }
      }
    }
    self.drift = max_drift
  }
  for idx in 0..<6 {
    self.prev[idx] = self.s[idx]
    self.prev[idx + 6] = self.s[idx + 6]
    self.prev[idx + 12] = self.s11_m2[idx]
    self.prev[idx + 18] = self.s21_m2[idx]
  }
  self.windows += 1
  if low {
    if self.windows >= 2 {
      self.status = GUIDE_LOW_SIGNAL
    }
  } else if self.windows >= 2 && max_drift <= GUIDE_DRIFT_TOL {
    self.status = GUIDE_READY
    self.ready_tick = n + 1
  } else if age >= GUIDE_MAX_AGE {
    self.status = GUIDE_UNCONVERGED
  }
}

///|
#export_name("port")
pub fn port(i : Int32) -> Double {
  guard lab.guide is Some(line) else { return 0.0 }
  if i < 0 || i >= 12 {
    return (lab.ticks - line.edited).to_double()
  }
  if line.status == GUIDE_INVALID_PORT {
    return 0.0
  }
  line.s[i]
}

///|
#export_name("guide_info")
pub fn guide_info(slot : Int32) -> Double {
  guard lab.guide is Some(line) else { return 0.0 }
  if slot >= 10 && slot < 16 {
    return line.psum[slot - 10]
  }
  if slot >= 20 && slot < 26 {
    let idx = slot - 20
    let r2 = line.s11_m2[idx]
    let t2 = line.s21_m2[idx]
    return (r2 * r2 + t2 * t2).sqrt()
  }
  if slot >= 30 && slot < 36 {
    return line.s21_m2[slot - 30]
  }
  if slot >= 40 && slot < 46 {
    return line.s11_m2[slot - 40]
  }
  match slot {
    0 => line.status.to_double()
    1 => line.drift
    2 => line.max_power_err
    3 => line.windows.to_double()
    4 => line.ready_tick.to_double()
    5 => line.fc1
    6 => line.fc2
    7 => line.flux_ratio
    _ => 0.0
  }
}
