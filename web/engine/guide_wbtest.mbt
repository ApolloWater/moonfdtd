///|
fn wait_guide(max_steps : Int32) -> Int32 {
  let mut left = max_steps
  while left > 0 && guide_info(0) < 2.0 {
    let chunk = if left > 60 { 60 } else { left }
    ignore(advance(chunk))
    left -= chunk
  }
  guide_info(0).to_int()
}

///|
test "modal waveguide converges with lossless unitarity and mode-2 conversion at m13" {
  setup(1, 0, 0.0, 12, 24.0, 1.5)
  assert_true(guide_info(0) == 0.0)
  assert_true(wait_guide(9800) == 2)
  assert_true(guide_info(2) < 0.03)
  for idx in 0..<6 {
    let psum = guide_info(10 + idx)
    assert_true(psum > 0.97 && psum < 1.03)
    assert_true(port(idx) > 0.001 && port(idx) < 1.05)
    assert_true(port(idx + 6) > 0.001 && port(idx + 6) < 1.05)
  }
  for idx in 0..<5 {
    assert_true(guide_info(20 + idx) == 0.0)
  }
  assert_true(guide_info(25) > 0.01)
  let s21_before = port(6)
  // Paint asymmetric dielectric post inside the vertical bend.
  assert_true(paint(164, 112, 6, 1, 2.0, 0) == 1)
  assert_true(guide_info(0) == 0.0)
  assert_true(wait_guide(9800) == 2)
  assert_true(guide_info(2) < 0.06)
  assert_true((port(6) - s21_before).abs() > 0.005)
  // Paint PEC over IN port plane -> immediate Port invalid, then restore via set_cell.
  assert_true(paint(76, 174, 2, 2, 1.5, 1) == 1)
  assert_true(guide_info(0) == 3.0 && port(0) == 0.0 && port(6) == 0.0)
  for y in 172..<=176 {
    for x in 74..<=78 {
      assert_true(set_cell(x, y, 1.0) == 1)
    }
  }
  finish_edit()
  assert_true(guide_info(0) == 0.0)
}

///|
test "set_phase and finish_edit restore custom array phases" {
  setup(0, 0, 0.0, 12, 24.0, 1.5)
  for j in 0..<13 {
    set_phase(j, (j - 6).to_double() * 90.0)
  }
  finish_edit()
  assert_true(opt_info(1) == 1.0)
  assert_true((elem_phase(7) - 90.0).abs() < 1.0e-9)
}
