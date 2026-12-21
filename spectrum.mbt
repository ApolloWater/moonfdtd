///|
/// Complex field with exp(-i omega t) analysis convention.
pub(all) struct Phasor {
  re : Double
  im : Double
}

///|
pub fn Phasor::magnitude(self : Phasor) -> Double {
  (self.re * self.re + self.im * self.im).sqrt()
}

///|
pub fn Phasor::phase(self : Phasor) -> Double {
  @math.atan2(self.im, self.re)
}

///|
pub fn Phasor::ratio(self : Phasor, reference : Phasor) -> Phasor raise Invalid {
  let z = reference.re * reference.re + reference.im * reference.im
  if z < 1.0e-24 || !z.is_finite() {
    raise Reference
  }
  {
    re: (self.re * reference.re + self.im * reference.im) / z,
    im: (self.im * reference.re - self.re * reference.im) / z,
  }
}

///|
pub struct Ports {
  priv g : Grid
  priv cells : Array[Int32]
  priv sums : Array[Phasor]
  priv mut n : Int32
  omega : Double
}

///|
/// Synchronous point probes at one angular frequency. Construct a bank for a sweep.
pub fn Ports::new(
  g : Grid,
  cells : Array[(Int32, Int32)],
  omega : Double,
) -> Ports raise Invalid {
  if cells.length() == 0 || !(omega > 0.0 && omega * g.dt < 3.141592653589793) {
    raise Signal
  }
  let ids = []
  for point in cells {
    ids.push(g.index(point.0, point.1))
  }
  {
    g,
    cells: ids,
    sums: Array::make(ids.length(), { re: 0.0, im: 0.0, }),
    n: 0,
    omega,
  }
}

///|
pub fn Ports::record(self : Ports) -> Unit {
  let a = self.omega * self.g.dt * self.n.to_double()
  let c = @math.cos(a)
  let s = @math.sin(a)
  for i, k in self.cells {
    let v = self.g.f[k]
    let p = self.sums[i]
    self.sums[i] = { re: p.re + v * c, im: p.im - v * s, }
  }
  self.n += 1
}

///|
pub fn Ports::read(self : Ports, i : Int32) -> Phasor raise Invalid {
  if i < 0 || i >= self.cells.length() {
    raise Outside
  }
  self.sums[i]
}

///|
pub struct Scattering {
  s11 : Phasor
  s21 : Phasor
}

///|
/// Subtract the incident trace at port zero. Normalize transmission by
/// the empty fixture at the requested output, removing its propagation phase.
pub fn Ports::scatter(
  self : Ports,
  empty : Ports,
  output~ : Int32 = 1,
) -> Scattering raise Invalid {
  if self.n != empty.n ||
    self.omega != empty.omega ||
    self.g.dt != empty.g.dt ||
    self.g.nx != empty.g.nx ||
    self.g.ny != empty.g.ny ||
    self.g.mode != empty.g.mode ||
    self.cells != empty.cells ||
    output <= 0 {
    raise Reference
  }
  let a = self.read(0).ratio(empty.read(0))
  {
    s11: { re: a.re - 1.0, im: a.im, },
    s21: self.read(output).ratio(empty.read(output)),
  }
}

///|
pub struct Contour {
  priv ports : Ports
}

///|
/// Pair each inner point with its outward neighbour on all four faces.
/// The exterior and both samples of each pair must be vacuum.
pub fn Contour::new(
  g : Grid,
  l : Int32,
  r : Int32,
  b : Int32,
  t : Int32,
  omega : Double,
) -> Contour raise Invalid {
  let m = g.pml + 2
  if l >= r ||
    b >= t ||
    l < m ||
    b < m ||
    r >= g.nx - m ||
    t >= g.ny - m ||
    g.periodic_y {
    raise Geometry
  }
  let points = []
  for y in b..<=t {
    points.push((l, y))
    points.push((l - 1, y))
    points.push((r, y))
    points.push((r + 1, y))
  }
  for x in l..<=r {
    points.push((x, b))
    points.push((x, b - 1))
    points.push((x, t))
    points.push((x, t + 1))
  }
  { ports: Ports::new(g, points, omega), }
}

///|
pub fn Contour::record(self : Contour) -> Unit {
  self.ports.record()
}

///|
/// Discrete Green identity against exp(+i k dot r). Returns a relative
/// far-field phasor, without the common radial factor.
pub fn Contour::far(self : Contour, theta : Double) -> Phasor raise Invalid {
  if !theta.is_finite() {
    raise Signal
  }
  let p = self.ports
  let kx = p.omega * @math.cos(theta)
  let ky = p.omega * @math.sin(theta)
  let mut re = 0.0
  let mut im = 0.0
  for j, k in p.cells {
    let a = kx * (k % p.g.nx).to_double() + ky * (k / p.g.nx).to_double()
    let sign = if j % 2 == 0 { 1.0 } else { -1.0 }
    let z = p.sums[j ^ 1]
    let c = sign * @math.cos(a)
    let s = sign * @math.sin(a)
    re += c * z.re - s * z.im
    im += s * z.re + c * z.im
  }
  { re, im, }
}
