///|
fn wait_ntff(max_steps : Int32) -> Int32 {
  let mut left = max_steps
  while left > 0 && ntff_status() < 2 {
    let chunk = if left > 40 { 40 } else { left }
    ignore(advance(chunk))
    left -= chunk
  }
  ntff_status()
}

///|
test "empty broadside NTFF converges, is symmetric, and matches ideal AF" {
  setup(0, 0, 0.0, 12, 24.0, 1.5)
  assert_true(wait_ntff(1800) == 2 && ntff_ref_ready() == 1)
  let peak = ntff_info(1)
  assert_true(peak > 0.0)
  for deg in [0, 10, 20, 30, 45, 60, 90, 120, 150] {
    let a = ntff_live(deg) / peak
    let b = ntff_live(-deg) / peak
    assert_true((a - b).abs() < 1.0e-3)
  }
  let mut max_err = 0.0
  for deg in -180..<=180 {
    let obs = ntff_live(deg) / peak
    let af = beam(deg.to_double(), 0.0)
    let err = (obs - af).abs()
    if err > max_err {
      max_err = err
    }
  }
  assert_true(max_err < 0.02)
}

///|
test "phase steering sign, obstacle A/B/A, lazy ref, and invalid guards" {
  setup(0, 0, 90.0, 12, 24.0, 1.5)
  assert_true(wait_ntff(1800) == 2 && ntff_ref_ready() == 1)
  let ref_peak = ntff_info(1)
  let pos30 = ntff_live(30) / ref_peak
  assert_true(pos30 > 0.95 && ntff_live(-30) / ref_peak < 0.2)
  // No-op tune must preserve converged NTFF.
  let ready_at = ntff_info(8)
  tune(90.0, 12, 24.0)
  assert_true(ntff_status() == 2 && ntff_info(8) == ready_at)
  // Paint a PEC baffle blocking the +30 deg beam path.
  for y in 58..<=112 {
    assert_true(paint(130, y, 4, 2, 1.5, 1) == 1)
  }
  assert_true(
    ntff_status() == 0 && ntff_live(30) == 0.0 && ntff_ref_ready() == 1,
  )
  assert_true(wait_ntff(2400) == 2 && ntff_ref_ready() == 1)
  // Ideal AF must stay unchanged while full-wave +30 deg drops sharply (> 3 dB).
  assert_true((beam(30.0, 90.0) - 1.0).abs() < 1.0e-3)
  let drop_db = 20.0 * @math.log10(ntff_live(30) / ref_peak)
  assert_true(drop_db < -3.0)
  // Lazy empty reference recalibration while obstacle is still present.
  tune(0.0, 12, 24.0)
  assert_true(ntff_ref_ready() == 0 && ntff_status() == 0)
  assert_true(wait_ntff(2400) == 2 && ntff_ref_ready() == 1)
  // Verify opposite sign steering (-90 deg -> peak at -30 deg).
  tune(-90.0, 12, 24.0)
  assert_true(wait_ntff(2400) == 2 && ntff_ref_ready() == 1)
  // Erase baffle and recover empty reference at -90 deg.
  for y in 54..<=118 {
    assert_true(paint(130, y, 6, 0, 1.5, 1) == 1)
  }
  assert_true(wait_ntff(2400) == 2 && ntff_ref_ready() == 1)
  let neg_ref_peak = ntff_info(1)
  let rec_db = 20.0 * @math.log10(ntff_live(-30) / ntff_ref(-30))
  assert_true(ntff_live(-30) / neg_ref_peak > 0.95 && rec_db.abs() < 0.15)
  // Mirror symmetry check against earlier +90 deg empty run.
  assert_true((ntff_ref(-30) / neg_ref_peak - pos30).abs() < 1.0e-3)
  assert_true((ntff_live(-30) / neg_ref_peak - pos30).abs() < 5.0e-3)
  // Negative guard: crossing contour rim invalidates measurement.
  assert_true(paint(24, 120, 2, 2, 1.5, 1) == 1)
  assert_true(ntff_status() == 3 && ntff_live(0) == 0.0)
  assert_true(paint(24, 120, 4, 0, 1.5, 1) == 1)
  assert_true(ntff_status() == 0)
  // Negative guard: occluding a TX source cell invalidates measurement.
  assert_true(paint(64, 120, 1, 2, 1.5, 1) == 1)
  assert_true(ntff_status() == 4 && ntff_live(0) == 0.0)
  assert_true(paint(64, 120, 2, 0, 1.5, 1) == 1)
  assert_true(wait_ntff(2400) == 2)
}

///|
fn run_opt(target : Double, max_steps : Int32) -> Int32 {
  if opt_start(target) != 1 {
    return -1
  }
  let mut left = max_steps
  while left > 0 && opt_info(0) == 1.0 {
    let chunk = if left > 40 { 40 } else { left }
    ignore(opt_step(chunk))
    left -= chunk
  }
  opt_info(0).to_int()
}

///|
test "adjoint reciprocity matches empty 90 deg lag, recovers baffle, boosts reflector, guards rim" {
  // 1. Empty space at +30 deg should recover ~+90 deg uniform phase lag.
  setup(0, 0, 0.0, 12, 24.0, 1.5)
  assert_true(wait_ntff(1800) == 2 && ntff_ref_ready() == 1)
  assert_true(run_opt(30.0, 2400) == 2 && opt_info(1) == 1.0)
  for j in 0..<12 {
    let mut d = elem_phase(j + 1) - elem_phase(j)
    while d > 180.0 {
      d -= 360.0
    }
    while d < -180.0 {
      d += 360.0
    }
    assert_true((d - 90.0).abs() < 1.0)
  }
  assert_true(wait_ntff(2400) == 2)
  let empty_opt_db = 20.0 * @math.log10(ntff_live(30) / ntff_info(1))
  assert_true(empty_opt_db > -0.05)

  // 2. PEC baffle recovery matches adjoint prediction.
  tune(90.0, 12, 24.0)
  assert_true(opt_info(1) == 0.0 && opt_info(2) == 0.0)
  assert_true(wait_ntff(2400) == 2 && ntff_ref_ready() == 1)
  let ref_peak = ntff_info(1)
  for y in 58..<=112 {
    assert_true(paint(130, y, 4, 2, 1.5, 1) == 1)
  }
  assert_true(wait_ntff(2400) == 2)
  let before_db = 20.0 * @math.log10(ntff_live(30) / ref_peak)
  assert_true(before_db < -3.0)
  assert_true(run_opt(30.0, 2400) == 2 && opt_info(2) == 1.0)
  let pred_gain = opt_info(5)
  assert_true(wait_ntff(2400) == 2)
  let actual_gain = 20.0 * @math.log10(ntff_live(30) / ntff_before(30))
  assert_true(actual_gain > 0.8)
  assert_true((actual_gain - pred_gain).abs() < 0.15)
  // 2b. PEC baffle + dielectric block gives large (>4 dB) recovery.
  tune(90.0, 12, 24.0)
  for y in 95..<=145 {
    for x in 160..<=185 {
      assert_true(paint(x, y, 1, 1, 1.65, 1) == 1)
    }
  }
  assert_true(wait_ntff(2400) == 2 && ntff_ref_ready() == 1)
  let bd_before = 20.0 * @math.log10(ntff_live(30) / ntff_info(1))
  assert_true(bd_before < -6.0)
  assert_true(run_opt(30.0, 2400) == 2 && opt_info(2) == 1.0)
  let bd_pred = opt_info(5)
  assert_true(wait_ntff(2400) == 2)
  let bd_gain = 20.0 * @math.log10(ntff_live(30) / ntff_before(30))
  assert_true(bd_gain > 3.5)
  assert_true((bd_gain - bd_pred).abs() < 0.15)
  // Calling tune with the same 90 deg must exit custom phase mode.
  tune(90.0, 12, 24.0)
  assert_true(opt_info(1) == 0.0 && opt_info(2) == 0.0)

  // 3. Invalid rim/source must refuse optimization.
  assert_true(paint(24, 120, 2, 2, 1.5, 1) == 1)
  assert_true(opt_start(30.0) == 0)
  assert_true(paint(24, 120, 4, 0, 1.5, 1) == 1)
  assert_true(paint(64, 120, 1, 2, 1.5, 1) == 1)
  assert_true(opt_start(30.0) == 0)

  // 4. Back PEC reflector constructive boost above empty reference.
  setup(0, 0, 90.0, 12, 24.0, 1.5)
  assert_true(wait_ntff(1800) == 2 && ntff_ref_ready() == 1)
  let r_peak = ntff_info(1)
  for y in 42..<=198 {
    assert_true(paint(55, y, 2, 2, 1.5, 1) == 1)
  }
  assert_true(run_opt(30.0, 2400) == 2)
  assert_true(wait_ntff(2400) == 2)
  let boost_db = 20.0 * @math.log10(ntff_live(30) / r_peak)
  assert_true(boost_db > 1.0)
}
