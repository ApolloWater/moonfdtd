// Avoid constructing one probe record per pixel on bulk exports.

///|
fn Grid::edge_square(self : Grid, k : Int32, low : Int32) -> Double {
  let u = self.u[k] + self.u[k - 1]
  let v = self.v[k] + self.v[low]
  0.25 * (u * u + v * v)
}

///|
pub struct Reading {
  scalar : Double
  electric2 : Double
  energy : Double
  sx : Double
  sy : Double
}

// Spatially collocate the two bracketing faces. Edges trail by half a step.

///|
fn Grid::read_cell(self : Grid, k : Int32) -> Reading {
  let low = if k < self.nx { k + self.nx * (self.ny - 1) } else { k - self.nx }
  let u = 0.5 * (self.u[k] + self.u[k - 1])
  let v = 0.5 * (self.v[k] + self.v[low])
  let f = self.f[k]
  let (e, h) = if self.mode == TMz {
    (f * f, u * u + v * v)
  } else {
    (u * u + v * v, f * f)
  }
  {
    scalar: f,
    electric2: e,
    energy: 0.5 * (self.eps[k] * e + h),
    sx: -f * u,
    sy: -f * v,
  }
}

///|
/// Electromagnetic energy only, excluding oscillator storage.
pub fn Grid::probe(self : Grid, x : Int32, y : Int32) -> Reading raise Invalid {
  self.read_cell(self.index(x, y))
}

///|
/// Exponentially weighted electric intensity. Use weight = 1/count
/// on consecutive samples for a cumulative arithmetic mean.
pub fn Grid::average(
  self : Grid,
  out : FixedArray[Double],
  weight : Double,
) -> Unit raise Invalid {
  if out.length() != self.f.length() || !(weight > 0.0 && weight <= 1.0) {
    raise Signal
  }
  if self.mode == TMz {
    let f = self.f
    for k in 0..<f.length() {
      out[k] += weight * (f[k] * f[k] - out[k])
    }
  } else {
    let m = if self.periodic_y { 0 } else { 1 }
    for y in m..<(self.ny - m) {
      let dy = if y == 0 { self.nx * (1 - self.ny) } else { self.nx }
      for x in 1..<(self.nx - 1) {
        let k = y * self.nx + x
        out[k] += weight * (self.edge_square(k, k - dy) - out[k])
      }
    }
  }
}

///|
pub fn Grid::energy_frame(
  self : Grid,
  out : FixedArray[Double],
) -> Unit raise Invalid {
  if out.length() != self.f.length() {
    raise Geometry
  }
  let m = if self.periodic_y { 0 } else { 1 }
  out.fill(0.0)
  for y in m..<(self.ny - m) {
    let dy = if y == 0 { self.nx * (1 - self.ny) } else { self.nx }
    for x in 1..<(self.nx - 1) {
      let k = y * self.nx + x
      let a = self.f[k] * self.f[k]
      let b = self.edge_square(k, k - dy)
      out[k] = if self.mode == TMz {
        0.5 * (self.eps[k] * a + b)
      } else {
        0.5 * (self.eps[k] * b + a)
      }
    }
  }
}
