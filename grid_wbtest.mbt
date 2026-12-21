///|
test "reject invalid geometry, Courant step, samples and materials" {
  assert_true(
    try {
      ignore(Grid::new(20, 20, 0.71, 4))
      false
    } catch {
      Courant => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(Grid::new(20, 20, 0.5, 8))
      false
    } catch {
      Geometry => true
      _ => false
    },
  )
  let g = Grid::new(30, 30, 0.5, 6)
  assert_true(
    try {
      ignore(g.add(0, 9, 1.0))
      false
    } catch {
      Outside => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(g.medium(5, 5, 0.2))
      false
    } catch {
      Material => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(g.disperse(8, 8, 4.0, 0.1, 0.2))
      false
    } catch {
      Material => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(Plane::new(g, 2, 20, 9, 20))
      false
    } catch {
      Geometry => true
      _ => false
    },
  )
  g.medium(8, 8, 1.0, pec=true)
  assert_true(
    try {
      ignore(g.add(8, 8, 1.0))
      false
    } catch {
      Signal => true
      _ => false
    },
  )
}

///|
test "rectangular injection leaves the scattered region dark" {
  for mode in [TMz, TEz] {
    let g = Grid::new(64, 42, 0.6, 6, mode~)
    let wave = Plane::new(g, 12, 51, 10, 31)
    let mut peak = 0.0
    for n in 0..<130 {
      let a = (n.to_double() - 20.0) / 7.0
      wave.step(@math.exp(-a * a))
      assert_true(g.sample(30, 8).abs() < 1.0e-12)
      assert_true(g.sample(53, 25).abs() < 1.0e-12)
      if g.sample(30, 21) > peak {
        peak = g.sample(30, 21)
      }
    }
    assert_true(peak > 0.9)
  }
}

///|
test "passive pole recurrence and stability" {
  for resonance in [0.0, 0.3] {
    let g = Grid::new(32, 32, 0.5, 7)
    g.disperse(16, 16, 0.4, resonance, 0.05)
    g.add(16, 16, 1.0)
    g.step()
    assert_true((g.sample(16, 16) + 0.04 / 1.0125).abs() < 1.0e-12)
    for _ in 0..<400 {
      g.step()
    }
    assert_true(g.sample(16, 16).abs() < 0.05)
  }
}

///|
test "periodic zero stretch wraps the last half cell without division" {
  let g = Grid::new(40, 5, 0.6, 8, periodic_y=true)
  for y in 0..<5 {
    g.add(20, y, 1.0)
  }
  for _ in 0..<80 {
    g.step()
  }
  assert_true(g.sample(20, 4).is_finite())
  assert_true(g.sample(20, 0) == g.sample(20, 4))
}
