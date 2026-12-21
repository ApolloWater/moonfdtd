///|
/// A +x plane wave in a closed total-field rectangle, driven from a
/// separate Yee line. Keep both sides of the contour in vacuum.
pub struct Plane {
  priv g : Grid
  priv l : Int32
  priv r : Int32
  priv b : Int32
  priv t : Int32
  priv e : FixedArray[Double]
  priv h : FixedArray[Double]
}

///|
pub fn Plane::new(
  g : Grid,
  l : Int32,
  r : Int32,
  b : Int32,
  t : Int32,
) -> Plane raise Invalid {
  let m = g.pml + 2
  if g.periodic_y ||
    l < m ||
    b < m ||
    r >= g.nx - m ||
    t >= g.ny - m ||
    l >= r ||
    b >= t {
    raise Geometry
  }
  {
    g,
    l,
    r,
    b,
    t,
    e: FixedArray::make(g.nx + 40, 0.0),
    h: FixedArray::make(g.nx + 40, 0.0),
  }
}

///|
/// Advance the bound grid once. The 1D line ends with a first-order Mur exit.
pub fn Plane::step(self : Plane, drive : Double) -> Unit raise Invalid {
  if !drive.is_finite() {
    raise Signal
  }
  let { g, l, r, b, t, e, h, } = self
  let w = g.nx
  let s = g.dt
  let end = e.length() - 1
  e[0] = drive
  g.edges()
  for y in b..<=t {
    g.u[y * w + l - 1] -= s * e[l]
    g.u[y * w + r] += s * e[r]
  }
  for x in l..<=r {
    g.v[(b - 1) * w + x] -= s * e[x]
    g.v[t * w + x] += s * e[x]
  }
  for i in 0..<end {
    h[i] += s * (e[i + 1] - e[i])
  }
  g.centers()
  for y in b..<=t {
    g.f[y * w + l] -= s * h[l - 1]
    g.f[y * w + r] += s * h[r]
  }
  let old = e[end - 1]
  for i in 1..<end {
    e[i] += s * (h[i] - h[i - 1])
  }
  e[end] = old + (s - 1.0) / (s + 1.0) * (e[end - 1] - e[end])
}
