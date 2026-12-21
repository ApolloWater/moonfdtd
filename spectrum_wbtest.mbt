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

///|
test "separate probe positions, output selection and record lengths" {
  let g = Grid::new(28, 24, 0.6, 5)
  let cells = [(9, 12), (14, 12), (19, 12)]
  let p = Ports::new(g, cells, 0.4)
  let q = Ports::new(g, cells, 0.4)
  for pt in cells {
    g.add(pt.0, pt.1, 1.0)
  }
  q.record()
  assert_true(
    try {
      ignore(p.scatter(q))
      false
    } catch {
      Reference => true
      _ => false
    },
  )
  g.add(9, 12, -0.2)
  g.add(19, 12, -0.7)
  p.record()
  let s = p.scatter(q, output=2)
  assert_true((s.s11.re + 0.2).abs() < 1.0e-12)
  assert_true((s.s21.re - 0.3).abs() < 1.0e-12)
  assert_true(
    try {
      ignore(p.read(3))
      false
    } catch {
      Outside => true
      _ => false
    },
  )
}
