///|
/// Units: cell pitch, vacuum speed and impedance are one.
#derive(Eq, Debug)
pub(all) enum Mode {
  TMz
  TEz
}

///|
#derive(Debug)
pub suberror Invalid {
  Geometry
  Courant
  Outside
  Material
  Signal
  Reference
}

///|
priv struct Stretch {
  b : FixedArray[Double]
  c : FixedArray[Double]
}

// Cubic conductivity, complex frequency shift, kappa = 1.

///|
fn stretch(n : Int32, p : Int32, dt : Double, offset : Double) -> Stretch {
  let b = FixedArray::make(n, 1.0)
  let c = FixedArray::make(n, 0.0)
  for i in 0..<n {
    let x = i.to_double() + offset
    let d = if x < (n - 1).to_double() - x {
      x
    } else {
      (n - 1).to_double() - x
    }
    if p > 0 && d < p.to_double() {
      let u = 1.0 - d / p.to_double()
      let sigma = 18.0 * u * u * u / p.to_double()
      let rate = sigma + 0.04 * (1.0 - u)
      b[i] = @math.exp(-rate * dt)
      c[i] = sigma / rate * (b[i] - 1.0)
    }
  }
  { b, c, }
}

///|
priv struct Pole {
  k : Int32
  a : Double
  b : Double
  drive : Double
  mut p : Double
  mut prev : Double
}

///|
/// The scalar component is Ez (TMz) or Hz (TEz).
pub struct Grid {
  nx : Int32
  ny : Int32
  dt : Double
  mode : Mode
  pml : Int32
  periodic_y : Bool
  priv f : FixedArray[Double]
  priv u : FixedArray[Double]
  priv v : FixedArray[Double]
  priv eps : FixedArray[Double]
  priv metal : FixedArray[Bool]
  priv sx : Stretch
  priv sy : Stretch
  priv hx : Stretch
  priv hy : Stretch
  priv fx : FixedArray[Double]
  priv fy : FixedArray[Double]
  priv ux : FixedArray[Double]
  priv vy : FixedArray[Double]
  priv poles : Array[Pole]
}

///|
/// Use periodic_y for a transverse unit cell. Zero thickness disables CPML.
pub fn Grid::new(
  nx : Int32,
  ny : Int32,
  dt : Double,
  pml : Int32,
  mode~ : Mode = TMz,
  periodic_y~ : Bool = false,
) -> Grid raise Invalid {
  if nx < 5 ||
    ny < 5 ||
    nx > 8000000 / ny ||
    pml < 0 ||
    pml > (nx - 5) / 2 ||
    (!periodic_y && pml > (ny - 5) / 2) {
    raise Geometry
  }
  if !(dt > 0.0 && dt <= 0.7071067811865475) {
    raise Courant
  }
  let n = nx * ny
  let py = if periodic_y { 0 } else { pml }
  let zero = fn() { FixedArray::make(n, 0.0) }
  {
    nx,
    ny,
    dt,
    mode,
    pml,
    periodic_y,
    f: zero(),
    u: zero(),
    v: zero(),
    eps: FixedArray::make(n, 1.0),
    metal: FixedArray::make(n, false),
    sx: stretch(nx, pml, dt, 0.0),
    sy: stretch(ny, py, dt, 0.0),
    hx: stretch(nx, pml, dt, 0.5),
    hy: stretch(ny, py, dt, 0.5),
    fx: zero(),
    fy: zero(),
    ux: zero(),
    vy: zero(),
    poles: [],
  }
}

///|
fn Grid::index(self : Grid, x : Int32, y : Int32) -> Int32 raise Invalid {
  if x <= 0 ||
    x >= self.nx - 1 ||
    y < 0 ||
    y >= self.ny ||
    (!self.periodic_y && (y == 0 || y == self.ny - 1)) {
    raise Outside
  }
  y * self.nx + x
}

///|
pub fn Grid::sample(self : Grid, x : Int32, y : Int32) -> Double raise Invalid {
  self.f[self.index(x, y)]
}

///|
pub fn Grid::add(
  self : Grid,
  x : Int32,
  y : Int32,
  value : Double,
) -> Unit raise Invalid {
  let k = self.index(x, y)
  if !value.is_finite() || self.metal[k] {
    raise Signal
  }
  self.f[k] += value
}

///|
pub fn Grid::medium(
  self : Grid,
  x : Int32,
  y : Int32,
  epsilon : Double,
  pec~ : Bool = false,
) -> Unit raise Invalid {
  let k = self.index(x, y)
  if !(epsilon >= 1.0 && epsilon <= 1.0e8) {
    raise Material
  }
  for pole in self.poles {
    if pole.k == k {
      raise Material
    }
  }
  self.eps[k] = epsilon
  self.metal[k] = pec
  if pec {
    self.f[k] = 0.0
  }
}

///|
/// P'' + gamma P' + omega0^2 P = plasma^2 Ez. Zero omega0 selects Drude.
/// One passive pole per TMz cell. Reserve space below the leapfrog limit.
pub fn Grid::disperse(
  self : Grid,
  x : Int32,
  y : Int32,
  plasma : Double,
  omega0 : Double,
  gamma : Double,
) -> Unit raise Invalid {
  let k = self.index(x, y)
  let h = self.dt
  if self.mode != TMz ||
    self.metal[k] ||
    !(plasma > 0.0 &&
    omega0 >= 0.0 &&
    gamma >= 0.0 &&
    gamma * h < 2.0 &&
    h * h * (8.0 + omega0 * omega0 + plasma * plasma) < 4.0) {
    raise Material
  }
  for pole in self.poles {
    if pole.k == k {
      raise Material
    }
  }
  let z = 1.0 + 0.5 * gamma * h
  self.poles.push({
    k,
    a: (2.0 - h * h * omega0 * omega0) / z,
    b: (0.5 * gamma * h - 1.0) / z,
    drive: h * h * plasma * plasma / z,
    p: 0.0,
    prev: 0.0,
  })
}

///|
fn Stretch::apply(
  self : Stretch,
  i : Int32,
  k : Int32,
  delta : Double,
  psi : FixedArray[Double],
) -> Double {
  if self.c[i] == 0.0 {
    return delta
  }
  psi[k] = self.b[i] * psi[k] + self.c[i] * delta
  delta + psi[k]
}

// (u,v) = (Hy,-Hx) in TMz and (-Ey,Ex) in TEz.

///|
fn Grid::edges(self : Grid) -> Unit {
  let w = self.nx
  let te = self.mode == TEz
  for y in 0..<self.ny {
    let last = y == self.ny - 1
    for x in 0..<(w - 1) {
      let k = y * w + x
      let r = k + 1
      let t = if last { x } else { k + w }
      let du = self.dt * self.hx.apply(x, k, self.f[r] - self.f[k], self.ux)
      if te {
        if self.metal[k] || self.metal[r] {
          self.u[k] = 0.0
        } else {
          self.u[k] += 2.0 * du / (self.eps[k] + self.eps[r])
        }
      } else {
        self.u[k] += du
      }
      if !last || self.periodic_y {
        let dv = self.dt * self.hy.apply(y, k, self.f[t] - self.f[k], self.vy)
        if te {
          if self.metal[k] || self.metal[t] {
            self.v[k] = 0.0
          } else {
            self.v[k] += 2.0 * dv / (self.eps[k] + self.eps[t])
          }
        } else {
          self.v[k] += dv
        }
      }
    }
  }
}

///|
fn Grid::centers(self : Grid) -> Unit {
  for pole in self.poles {
    let next = pole.a * pole.p +
      pole.b * pole.prev +
      pole.drive * self.f[pole.k]
    self.f[pole.k] -= (next - pole.p) / self.eps[pole.k]
    pole.prev = pole.p
    pole.p = next
  }
  let w = self.nx
  let margin = if self.periodic_y { 0 } else { 1 }
  for y in margin..<(self.ny - margin) {
    let row = y * w
    let below = if y == 0 { (self.ny - 1) * w } else { row - w }
    for x in 1..<(w - 1) {
      let k = row + x
      if !self.metal[k] {
        let dx = self.sx.apply(x, k, self.u[k] - self.u[k - 1], self.fx)
        let dy = self.sy.apply(y, k, self.v[k] - self.v[below + x], self.fy)
        let e = if self.mode == TMz { self.eps[k] } else { 1.0 }
        self.f[k] += self.dt * (dx + dy) / e
      }
    }
  }
}

///|
pub fn Grid::step(self : Grid) -> Unit {
  self.edges()
  self.centers()
}
