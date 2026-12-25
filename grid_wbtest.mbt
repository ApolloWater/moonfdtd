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

// The leapfrog invariant pairs the two half steps on either side of Ez or Hz.

///|
fn invariant(g : Grid) -> Double {
  let mut sum = 0.0
  let te = g.mode == TEz
  for y in 0..<g.ny {
    for x in 0..<g.nx {
      let k = y * g.nx + x
      let e = if te { 1.0 } else { g.eps[k] }
      sum += e * g.f[k] * g.f[k]
      if x + 1 < g.nx {
        let mu = if te { (g.eps[k] + g.eps[k + 1]) / 2.0 } else { 1.0 }
        sum += g.u[k] * (mu * g.u[k] + g.dt * (g.f[k + 1] - g.f[k]))
      }
      if y + 1 < g.ny {
        let mu = if te { (g.eps[k] + g.eps[k + g.nx]) / 2.0 } else { 1.0 }
        sum += g.v[k] * (mu * g.v[k] + g.dt * (g.f[k + g.nx] - g.f[k]))
      }
    }
  }
  sum
}

///|
test "lossless heterogeneous cavity conserves staggered energy" {
  for mode in [TMz, TEz] {
    let g = Grid::new(31, 27, 0.68, 0, mode~)
    for y in 1..<26 {
      g.medium(16, y, 2.25)
    }
    g.add(14, 10, 1.0)
    for _ in 0..<240 {
      g.step()
    }
    assert_true((invariant(g) - 1.0).abs() < 1.0e-11)
  }
}

///|
test "PEC blocks transmission in both polarizations" {
  for mode in [TMz, TEz] {
    let g = Grid::new(41, 31, 0.6, 6, mode~)
    for y in 1..<30 {
      g.medium(20, y, 1.0, pec=true)
    }
    g.add(14, 15, 1.0)
    for _ in 0..<90 {
      g.step()
      assert_true(g.sample(26, 15) == 0.0)
    }
  }
}

///|
test "Lorentz and Drude steady-state complex susceptibility" {
  for w0 in [0.0, 0.35] {
    let g = Grid::new(9, 9, 0.5, 0)
    g.disperse(4, 4, 0.32, w0, 0.08)
    let w = 2.0 * 3.141592653589793 / 40.0
    let mut re = 0.0
    let mut im = 0.0
    for n in 0..<2400 {
      let phase = w * n.to_double() * g.dt
      // Force a prescribed field to isolate the material response.
      g.f[40] = @math.cos(phase)
      if n >= 1600 {
        re += g.poles[0].p * @math.cos(phase) / 400.0
        im -= g.poles[0].p * @math.sin(phase) / 400.0
      }
      g.centers()
    }
    let a = w0 * w0 - w * w
    let b = 0.08 * w
    let strength = 0.32 * 0.32 / (a * a + b * b)
    assert_true((re - strength * a).abs() < 0.005)
    assert_true((im + strength * b).abs() < 0.005)
  }
}

///|
test "batched stencil matches the unsplit reference at seams and corners" {
  for mode in [TMz, TEz] {
    for periodic in [true, false] {
      let a = Grid::new(32, 27, 0.64, 7, mode~, periodic_y=periodic)
      let b = Grid::new(32, 27, 0.64, 7, mode~, periodic_y=periodic)
      for g in [a, b] {
        g.medium(17, 11, 2.25)
        g.add(15, 16, 1.0)
      }
      a.advance(80)
      let out = FixedArray::make(32 * 27, 0.0)
      a.snapshot(out)
      let m = if periodic { 0 } else { 1 }
      for _ in 0..<80 {
        for y in 0..<(27 - m) {
          for x in 0..<31 {
            let k = y * 32 + x
            let t = (k + 32) % (32 * 27)
            let ex = if mode == TEz {
              (b.eps[k] + b.eps[k + 1]) / 2.0
            } else {
              1.0
            }
            let ey = if mode == TEz { (b.eps[k] + b.eps[t]) / 2.0 } else { 1.0 }
            b.u[k] += b.dt * b.hx.apply(x, k, b.f[k + 1] - b.f[k], b.ux) / ex
            b.v[k] += b.dt * b.hy.apply(y, k, b.f[t] - b.f[k], b.vy) / ey
          }
        }
        for y in m..<(27 - m) {
          for x in 1..<31 {
            let k = y * 32 + x
            let dx = b.sx.apply(x, k, b.u[k] - b.u[k - 1], b.fx)
            let dy = b.sy.apply(
              y,
              k,
              b.v[k] - b.v[(k + 26 * 32) % (32 * 27)],
              b.fy,
            )
            b.f[k] += b.dt *
              (dx + dy) /
              (if mode == TMz { b.eps[k] } else { 1.0 })
          }
        }
      }
      for i in 0..<out.length() {
        assert_true((out[i] - b.f[i]).abs() < 1.0e-12)
      }
      assert_true(
        try {
          a.snapshot([0.0])
          false
        } catch {
          Geometry => true
          _ => false
        },
      )
    }
  }
}

///|
test "multipole coupling uses a common field and a combined stability bound" {
  for mode in [TMz, TEz] {
    let g = Grid::new(16, 16, 0.5, 2, mode~)
    g.disperse(8, 8, 2.0, 0.0, 0.0)
    g.disperse(8, 8, 1.0, 0.2, 0.0)
    assert_true(
      try {
        g.disperse(8, 8, 2.0, 0.0, 0.0)
        false
      } catch {
        Material => true
        _ => false
      },
    )
    assert_true(
      try {
        g.medium(8, 8, 2.0)
        false
      } catch {
        Material => true
        _ => false
      },
    )
    let k = 136
    g.f[k] = 1.0
    g.u[k] = 1.0
    g.v[k] = 1.0
    g.polarize()
    if mode == TMz {
      assert_true(g.f[k] == -0.25)
    } else {
      assert_true(g.u[k] == 0.375 && g.v[k] == 0.375)
    }
  }
}

///|
test "oblique TFSF validates inputs and isolates TMz/TEz vacuum fields" {
  let gp = Grid::new(40, 20, 0.6, 6, periodic_y=true)
  assert_true(
    try {
      let _ = Plane::oblique(gp, 10, 29, 2, 17, 0.5)
      false
    } catch {
      Geometry => true
      _ => false
    },
  )
  let gv = Grid::new(64, 64, 0.6, 8)
  for ang in [0.0 / 0.0, 1.0 / 0.0] {
    assert_true(
      try {
        let _ = Plane::oblique(gv, 16, 47, 16, 47, ang)
        false
      } catch {
        Signal => true
        _ => false
      },
    )
  }
  for f in [0.0, -0.05, 0.45] {
    assert_true(
      try {
        let _ = Plane::oblique(gv, 16, 47, 16, 47, 0.5, freq=f)
        false
      } catch {
        Signal => true
        _ => false
      },
    )
  }
  let deg_rad = 3.141592653589793 / 180.0
  for mode in [TMz, TEz] {
    for deg in [45.0, 30.0] {
      let g = Grid::new(96, 96, 0.6, 12, mode~)
      let p = Plane::oblique(g, 24, 71, 24, 71, deg * deg_rad, freq=0.05)
      let mut tf = 0.0
      let mut sf = 0.0
      for n in 0..<140 {
        let ramp = if n < 50 {
          0.5 - 0.5 * @math.cos(n.to_double() * 3.141592653589793 / 50.0)
        } else {
          1.0
        }
        p.step(
          ramp * @math.sin(2.0 * 3.141592653589793 * 0.05 * n.to_double() * 0.6),
        )
        let a = g.sample(48, 48).abs()
        if a > tf {
          tf = a
        }
        for k in 20..<=75 {
          for
            v in [
              g.sample(k, 20).abs(),
              g.sample(k, 75).abs(),
              g.sample(20, k).abs(),
              g.sample(75, k).abs(),
            ] {
            if v > sf {
              sf = v
            }
          }
        }
      }
      let ratio = sf / tf
      if deg == 45.0 {
        assert_true(tf > 0.8 && ratio < 1.0e-12)
      } else {
        assert_true(tf > 0.8 && ratio < 1.0e-3)
      }
    }
  }
}
