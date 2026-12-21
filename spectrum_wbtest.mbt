///|
test "phasor phase, zero reference, Nyquist and contour guards" {
  let g = Grid::new(30, 30, 0.5, 5)
  let p = Ports::new(g, [(9, 10), (20, 10)], 0.2)
  assert_true(
    try {
      ignore(p.scatter(p))
      false
    } catch {
      Reference => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(Ports::new(g, [(2, 2)], 7.0))
      false
    } catch {
      Signal => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(Contour::new(g, 1, 9, 8, 12, 0.1))
      false
    } catch {
      Geometry => true
      _ => false
    },
  )
  g.add(9, 10, 1.0)
  g.add(20, 10, 2.0)
  p.record()
  let s = p.scatter(p)
  assert_true(s.s11.magnitude() == 0.0 && s.s21.magnitude() == 1.0)
  assert_true(p.read(1).phase() == 0.0)
}

///|
test "a centered radiator is invariant under quarter turns" {
  let g = Grid::new(49, 49, 0.6, 8)
  let box = Contour::new(g, 12, 36, 12, 36, 0.23)
  g.add(24, 24, 1.0)
  for _ in 0..<150 {
    g.step()
    box.record()
  }
  let a = box.far(0.0).magnitude()
  let b = box.far(1.5707963267948966).magnitude()
  assert_true(a > 0.01 && (a - b).abs() < 1.0e-10)
}
