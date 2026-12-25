///|
test "scatter mode converges, detects TFSF breach and silent vacuum" {
  setup(2, 2, 28.0, 12, 24.0, 1.6)
  assert_true(scat_status() == SCAT_SETTLING)
  let _ = advance(900)
  if scat_status() != SCAT_READY {
    let _ = advance(600)
  }
  assert_true(scat_status() == SCAT_READY)
  let fwd = scat_info(2)
  let back = scat_info(3)
  assert_true(fwd > 1.0 && back > 0.05 && scat_info(1) >= fwd)
  // Crossing TFSF box blocks valid scattering measurement
  assert_true(paint(SCAT_TL, 120, 3, 2, 1.6, 0) == 1)
  assert_true(scat_status() == SCAT_BAD_TFSF)
  // Crossing NTFF contour blocks rim validity
  setup(2, 2, 28.0, 12, 24.0, 1.6)
  assert_true(paint(SCAT_CL, 120, 3, 2, 1.6, 0) == 1)
  assert_true(scat_status() == SCAT_BAD_RIM)
  // Vacuum cylinder (n = 1.0) converges cleanly to silent floor
  setup(2, 3, -30.0, 12, 24.0, 1.0)
  let _ = advance(900)
  assert_true(scat_status() == SCAT_READY && scat_info(1) < 1.0e-3)
}
