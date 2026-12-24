///|
/// Normalized array amplitude, angle in degrees above broadside.
#export_name("beam")
pub fn beam(angle : Double, phase : Double) -> Double {
  let delta = lab.k * lab.pitch.to_double() * @math.sin(angle * RAD) -
    phase * RAD
  let mut s = 1.0
  for j in 1..<=6 {
    s += 2.0 * @math.cos(delta * j.to_double())
  }
  s.abs() / 13.0
}

///|
/// Normalized ideal array amplitude for the active per-element phases.
#export_name("beam_custom")
pub fn beam_custom(angle : Double) -> Double {
  let s_ang = lab.k * lab.pitch.to_double() * @math.sin(angle * RAD)
  let mut re = 0.0
  let mut im = 0.0
  for j in 0..<13 {
    let a = (j - 6).to_double() * s_ang - lab.elem_phase[j]
    re += @math.cos(a)
    im += @math.sin(a)
  }
  (re * re + im * im).sqrt() / 13.0
}

///|
#export_name("scan")
pub fn scan(target : Double) -> Int32 {
  let mut best = 0.0
  let mut phase = 0
  for i in 0..<=360 {
    let v = beam(target, (i - 180).to_double())
    if v > best {
      best = v
      phase = i - 180
    }
  }
  phase
}
