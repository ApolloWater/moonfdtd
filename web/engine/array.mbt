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
