///|
const TFSF_PI : Double = 3.141592653589793

///|
priv struct Tap {
  i : Int32
  w0 : Double
  w1 : Double
  w2 : Double
  w3 : Double
}

///|
fn make_tap(pos : Double) -> Tap {
  let fl = pos.floor()
  let u = pos - fl
  let w0 = -u * (u - 1.0) * (u - 2.0) / 6.0
  let w1 = (u + 1.0) * (u - 1.0) * (u - 2.0) / 2.0
  let w2 = -(u + 1.0) * u * (u - 2.0) / 2.0
  let w3 = (u + 1.0) * u * (u - 1.0) / 6.0
  { i: fl.to_int(), w0, w1, w2, w3, }
}

///|
fn eval_tap(arr : FixedArray[Double], tap : Tap) -> Double {
  let i = tap.i
  tap.w0 * arr[i - 1] +
  tap.w1 * arr[i] +
  tap.w2 * arr[i + 1] +
  tap.w3 * arr[i + 2]
}

///|
/// A plane wave in a closed total-field rectangle, driven from a separate
/// auxiliary Yee line. Keep both sides of the contour in vacuum.
struct Plane {
  g : Grid
  l : Int32
  r : Int32
  b : Int32
  t : Int32
  e : FixedArray[Double]
  h : FixedArray[Double]
  oblique : Bool
  s1 : Double
  ax : Double
  ay : Double
  left_e : FixedArray[Tap]
  right_e : FixedArray[Tap]
  bot_e : FixedArray[Tap]
  top_e : FixedArray[Tap]
  left_u : FixedArray[Tap]
  right_u : FixedArray[Tap]
  bot_v : FixedArray[Tap]
  top_v : FixedArray[Tap]
}

///|
fn empty_taps() -> FixedArray[Tap] {
  []
}

///|
fn check_plane_box(
  g : Grid,
  l : Int32,
  r : Int32,
  b : Int32,
  t : Int32,
) -> Unit raise Invalid {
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
}

///|
/// A +x plane wave in a closed total-field rectangle.
pub fn Plane::new(
  g : Grid,
  l : Int32,
  r : Int32,
  b : Int32,
  t : Int32,
) -> Plane raise Invalid {
  check_plane_box(g, l, r, b, t)
  let none = empty_taps()
  {
    g,
    l,
    r,
    b,
    t,
    e: FixedArray::make(g.nx + 40, 0.0),
    h: FixedArray::make(g.nx + 40, 0.0),
    oblique: false,
    s1: g.dt,
    ax: 1.0,
    ay: 0.0,
    left_e: none,
    right_e: none,
    bot_e: none,
    top_e: none,
    left_u: none,
    right_u: none,
    bot_v: none,
    top_v: none,
  }
}

///|
/// An arbitrary-angle plane wave in a closed total-field rectangle using a
/// dispersion- and impedance-matched 1D auxiliary Yee line with 4-point cubic
/// Lagrange interpolation. `angle` is in radians (0 along +x, +pi/2 along +y);
/// `freq` is the carrier frequency in cycles per cell (vacuum speed c = 1).
pub fn Plane::oblique(
  g : Grid,
  l : Int32,
  r : Int32,
  b : Int32,
  t : Int32,
  angle : Double,
  freq~ : Double = 0.05,
) -> Plane raise Invalid {
  check_plane_box(g, l, r, b, t)
  if !angle.is_finite() ||
    !freq.is_finite() ||
    !(freq > 0.0) ||
    !(@math.sin(TFSF_PI * freq * g.dt) < 0.999 * g.dt) {
    raise Signal
  }
  let ct = @math.cos(angle)
  let st = @math.sin(angle)
  let act = ct.abs()
  let ast = st.abs()
  let (d1, ax, ay) = if act < 1.0e-12 || ast < 1.0e-12 {
    let sx = if act < 1.0e-12 { 0.0 } else if ct > 0.0 { 1.0 } else { -1.0 }
    let sy = if ast < 1.0e-12 { 0.0 } else if st > 0.0 { 1.0 } else { -1.0 }
    (1.0, sx, sy)
  } else if freq < 1.0e-4 {
    let d = (ct * ct * ct * ct + st * st * st * st).sqrt()
    (d, ct, st)
  } else {
    let target = @math.sin(TFSF_PI * freq * g.dt)
    let rhs = target * target / (g.dt * g.dt)
    let max_dir = if act > ast { act } else { ast }
    let mut klo = 0.0
    let mut khi = TFSF_PI / max_dir
    for _ in 0..<80 {
      let km = 0.5 * (klo + khi)
      let sx = @math.sin(km * act * 0.5)
      let sy = @math.sin(km * ast * 0.5)
      if sx * sx + sy * sy < rhs {
        klo = km
      } else {
        khi = km
      }
    }
    let k2d = 0.5 * (klo + khi)
    let mut dlo = g.dt
    let mut dhi = 1.0
    for _ in 0..<80 {
      let dm = 0.5 * (dlo + dhi)
      let val = g.dt / dm * @math.sin(k2d * dm * 0.5)
      if val > target {
        dlo = dm
      } else {
        dhi = dm
      }
    }
    let d = 0.5 * (dlo + dhi)
    let denom = @math.sin(k2d * d * 0.5)
    let ix = d * @math.sin(k2d * ct * 0.5) / denom
    let iy = d * @math.sin(k2d * st * 0.5) / denom
    (d, ix, iy)
  }
  let s1 = g.dt / d1
  let x0 = if ct >= 0.0 { l.to_double() } else { r.to_double() }
  let y0 = if st >= 0.0 { b.to_double() } else { t.to_double() }
  let lead = 6.0
  let dpos = fn(x : Double, y : Double) -> Double {
    lead + ((x - x0) * ct + (y - y0) * st) / d1
  }
  let span = ((r - l + 2).to_double() * act + (t - b + 2).to_double() * ast) /
    d1
  let n1 = (lead + span).ceil().to_int() + 48
  let ny_face = t - b + 1
  let nx_face = r - l + 1
  let left_e = FixedArray::makei(ny_face, fn(j) {
    make_tap(dpos(l.to_double(), (b + j).to_double()))
  })
  let right_e = FixedArray::makei(ny_face, fn(j) {
    make_tap(dpos(r.to_double(), (b + j).to_double()))
  })
  let bot_e = FixedArray::makei(nx_face, fn(j) {
    make_tap(dpos((l + j).to_double(), b.to_double()))
  })
  let top_e = FixedArray::makei(nx_face, fn(j) {
    make_tap(dpos((l + j).to_double(), t.to_double()))
  })
  let left_u = FixedArray::makei(ny_face, fn(j) {
    make_tap(dpos(l.to_double() - 0.5, (b + j).to_double()) - 0.5)
  })
  let right_u = FixedArray::makei(ny_face, fn(j) {
    make_tap(dpos(r.to_double() + 0.5, (b + j).to_double()) - 0.5)
  })
  let bot_v = FixedArray::makei(nx_face, fn(j) {
    make_tap(dpos((l + j).to_double(), b.to_double() - 0.5) - 0.5)
  })
  let top_v = FixedArray::makei(nx_face, fn(j) {
    make_tap(dpos((l + j).to_double(), t.to_double() + 0.5) - 0.5)
  })
  {
    g,
    l,
    r,
    b,
    t,
    e: FixedArray::make(n1, 0.0),
    h: FixedArray::make(n1, 0.0),
    oblique: true,
    s1,
    ax,
    ay,
    left_e,
    right_e,
    bot_e,
    top_e,
    left_u,
    right_u,
    bot_v,
    top_v,
  }
}

///|
/// Advance the bound grid once. The 1D line ends with a first-order Mur exit.
pub fn Plane::step(self : Plane, drive : Double) -> Unit raise Invalid {
  if !drive.is_finite() {
    raise Signal
  }
  let { g, l, r, b, t, e, h, .. } = self
  let w = g.nx
  let s = g.dt
  let end = e.length() - 1
  e[0] = drive
  g.edges()
  if self.oblique {
    let ny_face = t - b + 1
    let nx_face = r - l + 1
    for j in 0..<ny_face {
      let row = (b + j) * w
      g.u[row + l - 1] -= s * eval_tap(e, self.left_e[j])
      g.u[row + r] += s * eval_tap(e, self.right_e[j])
    }
    for j in 0..<nx_face {
      let x = l + j
      g.v[(b - 1) * w + x] -= s * eval_tap(e, self.bot_e[j])
      g.v[t * w + x] += s * eval_tap(e, self.top_e[j])
    }
    let s1 = self.s1
    for i in 0..<end {
      h[i] += s1 * (e[i + 1] - e[i])
    }
    g.centers()
    let sx = s * self.ax
    let sy = s * self.ay
    for j in 0..<ny_face {
      let row = (b + j) * w
      g.f[row + l] -= sx * eval_tap(h, self.left_u[j])
      g.f[row + r] += sx * eval_tap(h, self.right_u[j])
    }
    for j in 0..<nx_face {
      let x = l + j
      g.f[b * w + x] -= sy * eval_tap(h, self.bot_v[j])
      g.f[t * w + x] += sy * eval_tap(h, self.top_v[j])
    }
    let old = e[end - 1]
    for i in 1..<end {
      e[i] += s1 * (h[i] - h[i - 1])
    }
    e[end] = old + (s1 - 1.0) / (s1 + 1.0) * (e[end - 1] - e[end])
  } else {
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
}
