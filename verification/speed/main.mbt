///|
fn main {
  let g = try! @fd.Grid::new(256, 192, 0.6, 12)
  for y in 30..<162 {
    try! g.medium(132, y, 2.25)
  }
  try! g.add(80, 96, 1.0)
  for _ in 0..<1200 {
    g.step()
  }
  println(try! g.sample(160, 96))
}
