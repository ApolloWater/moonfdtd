///|
test "clipped, hot-swappable solids, rails, slits and periodic holes" {
  for mode in [TMz, TEz] {
    let g = Grid::new(90, 64, 0.6, 8, mode~)
    g.add(20, 30, 1.0)
    g.advance(8)
    let before = g.sample(20, 30)
    g.paint(30, 30, Lens(15, 5, true), 2.25)
    assert_true(g.index_at(29, 30) == 1.0 && g.index_at(35, 30) == 1.5)
    g.paint(30, 30, Lens(15, 5, false), 4.0)
    assert_true(g.index_at(25, 30) == 2.0 && g.index_at(25, 44) == 1.0)
    g.paint(48, 30, Slits(29, 2, 10, 2), 1.0, pec=true)
    assert_true(g.index_at(48, 30) == 0.0 && g.index_at(48, 40) == 1.0)
    g.paint(60, 10, Rails(35, 9, 2, true), 1.0, pec=true)
    assert_true(g.index_at(60, 31) == 0.0 && g.index_at(62, 31) == 1.0)
    g.paint(8, 8, Lattice(3, 2, 7, 2), 4.0)
    assert_true(g.index_at(15, 15) == 2.0 && g.index_at(18, 15) == 1.0)
    g.brush(1, 1, 3, 1.0, pec=true, square=true)
    assert_true(g.index_at(4, 4) == 0.0)
    g.brush(4, 4, 2, 1.0)
    assert_true(g.index_at(4, 4) == 1.0 && g.index_at(2, 2) == 0.0)
    assert_true(g.sample(20, 30) == before)
    g.advance(120)
    assert_true(g.sample(20, 30).is_finite())
  }
}

///|
test "invalid shapes and locked strokes have no partial effect" {
  let g = Grid::new(24, 20, 0.5, 3)
  g.disperse(14, 10, 0.3, 0.2, 0.1)
  assert_true(
    try {
      g.brush(12, 10, 3, 4.0)
      false
    } catch {
      Material => true
      _ => false
    },
  )
  assert_true(g.index_at(10, 10) == 1.0)
  for
    shape in [
      Lens(4, 0, false),
      Disk(-1),
      Box(2, 0),
      Lattice(3, 2, 1, 2),
      Rails(0, 2, 2, true),
      Slits(8, 2, 4, 4),
    ] {
    assert_true(
      try {
        g.paint(8, 10, shape, 1.0)
        false
      } catch {
        Geometry => true
        _ => false
      },
    )
  }
}

///|
test "vacuum plane pulse transports equal integrated flux at two cuts" {
  for mode in [TMz, TEz] {
    let g = Grid::new(180, 5, 0.6, 20, mode~, periodic_y=true)
    let mean = FixedArray::make(900, 0.0)
    let energy = FixedArray::make(900, 0.0)
    let mut a = 0.0
    let mut b = 0.0
    let mut e = 0.0
    for n in 0..<255 {
      let t = (n.to_double() - 50.0) / 12.0
      for y in 0..<5 {
        g.add(40, y, t * @math.exp(-t * t))
      }
      g.step()
      let p = g.probe(80, 2)
      a += p.sx
      b += g.probe(120, 2).sx
      e += p.electric2
      g.average(mean, 1.0 / (n + 1).to_double())
      g.energy_frame(energy)
      assert_true(
        p.sy.abs() < 1.0e-12 && p.energy >= 0.0 && energy[440] == p.energy,
      )
    }
    assert_true(a > 0.1 && (a - b).abs() < 1.0e-5)
    assert_true((mean[440] * 255.0 - e).abs() < 1.0e-11)
  }
}

///|
test "interior strokes protect CPML and frames validate storage" {
  let g = Grid::new(32, 32, 0.6, 6, mode=TEz)
  for square in [true, false] {
    g.brush(7, 7, 5, 4.0, interior=true, square~)
    assert_true(g.index_at(6, 7) == 2.0 && g.index_at(5, 7) == 1.0)
  }
  assert_true(
    try {
      g.advance(-1)
      false
    } catch {
      Signal => true
      _ => false
    },
  )
  assert_true(
    try {
      g.energy_frame([])
      false
    } catch {
      Geometry => true
      _ => false
    },
  )
  assert_true(
    try {
      g.average(FixedArray::make(1024, 0.0), 1.1)
      false
    } catch {
      Signal => true
      _ => false
    },
  )
}
