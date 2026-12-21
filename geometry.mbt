///|
/// All dimensions are in cells. Box and rails start at a corner.
/// Disk and lens use the centre. Slits start at the screen midline,
/// lattice at the first hole. Positive y follows row order.
pub(all) enum Shape {
  Box(Int32, Int32)
  Disk(Int32)
  Lens(Int32, Int32, Bool)
  Rails(Int32, Int32, Int32, Bool)
  Slits(Int32, Int32, Int32, Int32)
  Lattice(Int32, Int32, Int32, Int32)
}

///|
/// Geometry is clipped to writable cells. A locked dispersive cell
/// rejects the whole primitive before any write takes place.
pub fn Grid::paint(
  self : Grid,
  x : Int32,
  y : Int32,
  shape : Shape,
  epsilon : Double,
  pec~ : Bool = false,
  interior~ : Bool = false,
) -> Unit raise Invalid {
  if !(epsilon >= 1.0 && epsilon <= 1.0e8) ||
    x < 0 ||
    x >= self.nx ||
    y < 0 ||
    y >= self.ny {
    raise Geometry
  }
  let (l, r, b, t) = match shape {
    Box(w, h) => {
      guard w > 0 && w <= self.nx && h > 0 && h <= self.ny else {
        raise Geometry
      }
      (0, w - 1, 0, h - 1)
    }
    Disk(d) => {
      guard d >= 0 && d <= 32000 else { raise Geometry }
      (-d, d, -d, d)
    }
    Lens(a, s, flat) => {
      guard a > 0 && a <= 32000 && s > 0 && s <= a else { raise Geometry }
      (if flat { 0 } else { -s }, s, -a, a)
    }
    Rails(len, gap, wall, vertical) => {
      guard len > 0 &&
        len <= 8000000 &&
        gap > 0 &&
        gap <= 8000000 &&
        wall > 0 &&
        wall <= 8000000 else {
        raise Geometry
      }
      let side = gap + 2 * wall - 1
      if vertical {
        (0, side, 0, len - 1)
      } else {
        (0, len - 1, 0, side)
      }
    }
    Slits(half, thick, sep, opening) => {
      guard half > 0 &&
        half <= self.ny &&
        thick > 0 &&
        thick <= self.nx &&
        sep > 0 &&
        sep <= half &&
        opening >= 0 &&
        opening < sep &&
        sep + opening <= half else {
        raise Geometry
      }
      (0, thick - 1, -half, half)
    }
    Lattice(cols, rows, period, d) => {
      guard cols > 0 &&
        rows > 0 &&
        period > 0 &&
        period <= 64000 &&
        d > 0 &&
        d <= (period - 1) / 2 &&
        cols <= 1 + self.nx / period &&
        rows <= 1 + self.ny / period else {
        raise Geometry
      }
      (-d, (cols - 1) * period + d, -d, (rows - 1) * period + d)
    }
  }
  let edge = if interior && self.pml > 1 { self.pml } else { 1 }
  let margin = if self.periodic_y { 0 } else { edge }
  let x0 = if x + l < edge { edge } else { x + l }
  let x1 = if x + r >= self.nx - edge { self.nx - edge } else { x + r + 1 }
  let y0 = if y + b < margin { margin } else { y + b }
  let y1 = if y + t >= self.ny - margin { self.ny - margin } else { y + t + 1 }
  let start = if self.poles.is_empty() { 1 } else { 0 }
  for pass in start..<2 {
    for j in y0..<y1 {
      let v = j - y
      for i in x0..<x1 {
        let u = i - x
        let inside = match shape {
          Box(_, _) => true
          Disk(d) => u * u + v * v <= d * d
          Lens(a, s, _) => {
            let radius = (a * a + s * s).to_double() / (2.0 * s.to_double())
            let dx = u.abs().to_double() + radius - s.to_double()
            dx * dx + (v * v).to_double() <= radius * radius + 1.0e-7
          }
          Rails(_, gap, wall, vertical) => {
            let q = if vertical { u } else { v }
            q < wall || q >= wall + gap
          }
          Slits(_, _, sep, opening) => (v.abs() - sep).abs() > opening
          Lattice(_, _, period, d) => {
            let dx = (u + period / 2) % period - period / 2
            let dy = (v + period / 2) % period - period / 2
            dx * dx + dy * dy <= d * d
          }
        }
        if inside {
          if pass == 0 {
            if self.locked(j * self.nx + i) {
              raise Material
            }
          } else {
            self.medium(i, j, epsilon, pec~)
          }
        }
      }
    }
  }
}

///|
/// A vacuum stroke erases either material. Square footprints include both endpoints.
pub fn Grid::brush(
  self : Grid,
  x : Int32,
  y : Int32,
  r : Int32,
  epsilon : Double,
  pec~ : Bool = false,
  interior~ : Bool = false,
  square~ : Bool = false,
) -> Unit raise Invalid {
  if !square {
    self.paint(x, y, Disk(r), epsilon, pec~, interior~)
    return
  }
  if r < 0 || r > 32000 || x < 0 || x >= self.nx || y < 0 || y >= self.ny {
    raise Geometry
  }
  let i = if x < r { 0 } else { x - r }
  let j = if y < r { 0 } else { y - r }
  let w = if x + r >= self.nx { self.nx - i } else { x + r + 1 - i }
  let h = if y + r >= self.ny { self.ny - j } else { y + r + 1 - j }
  self.paint(i, j, Box(w, h), epsilon, pec~, interior~)
}

///|
/// Zero marks PEC, otherwise returns the background refractive index.
pub fn Grid::index_at(
  self : Grid,
  x : Int32,
  y : Int32,
) -> Double raise Invalid {
  let k = self.index(x, y)
  if self.metal[k] {
    0.0
  } else {
    self.eps[k].sqrt()
  }
}
