///|
fn main {
  let g = try! @fd.Grid::new(96, 64, 0.6, 12)
  let wave = try! @fd.Plane::new(g, 18, 77, 16, 47)
  let mut peak = 0.0
  let mut leak = 0.0
  for n in 0..<170 {
    let t = (n.to_double() - 28.0) / 9.0
    try! wave.step(@math.exp(-t * t))
    let inside = (try! g.sample(48, 32)).abs()
    let outside = (try! g.sample(80, 32)).abs()
    if inside > peak {
      peak = inside
    }
    if outside > leak {
      leak = outside
    }
  }
  println("TMz | peak Ez = \{peak} | scattered peak = \{leak}")
}
