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
