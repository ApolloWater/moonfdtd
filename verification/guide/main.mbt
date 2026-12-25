///|
const PI : Double = 3.141592653589793

///|
const DT : Double = 0.6

///|
const WIN : Int32 = 600

///|
const WG : Int32 = 28

///|
fn measure(
  tag : String,
  g : @fd.Grid,
  in_x : Int32,
  in_y0 : Int32,
  out_x : Int32,
  out_y0 : Int32,
  steps : Int32,
) -> Unit raise @fd.Invalid {
  let psi1 = FixedArray::make(WG, 0.0)
  let psi2 = FixedArray::make(WG, 0.0)
  let norm = (2.0 / WG.to_double()).sqrt()
  for j in 1..<WG {
    let a = PI * j.to_double() / WG.to_double()
    psi1[j] = norm * @math.sin(a)
    psi2[j] = norm * @math.sin(2.0 * a)
  }
  let traces = FixedArray::make(8 * WIN, 0.0)
  let mut fin_sum = 0.0
  let mut fout_sum = 0.0
  let rec_start = steps - WIN
  for n in 0..<steps {
    let t = n.to_double() * DT
    let ramp = if t < 30.0 { 0.5 - 0.5 * @math.cos(t * PI / 30.0) } else { 1.0 }
    let mut v = 0.0
    let ph = (n % WIN).to_double() / WIN.to_double()
    for m in 8..<=13 {
      v += @math.sin(2.0 * PI * m.to_double() * ph)
    }
    for j in 1..<WG {
      g.add(32, in_y0 + j, v * ramp * 0.043 * psi1[j] * 3.7416573867739413)
    }
    g.step()
    if n >= rec_start {
      let s = n - rec_start
      let planes = [in_x, in_x + 1, out_x, out_x + 1]
      let ys = [in_y0, in_y0, out_y0, out_y0]
      for p in 0..<4 {
        let mut m1 = 0.0
        let mut m2 = 0.0
        for j in 1..<WG {
          let u = g.sample(planes[p], ys[p] + j)
          m1 += u * psi1[j]
          m2 += u * psi2[j]
        }
        traces[p * WIN + s] = m1
        traces[(p + 4) * WIN + s] = m2
      }
      for j in 1..<WG {
        fin_sum += g.probe(in_x, in_y0 + j).sx
        fout_sum += g.probe(out_x, out_y0 + j).sx
      }
    }
  }
  println(
    "flux \{tag} \{fin_sum / WIN.to_double()} \{fout_sum / WIN.to_double()}",
  )
  for m in 8..<=13 {
    let w = 2.0 * PI * m.to_double() / WIN.to_double()
    for ch in 0..<8 {
      let mut re = 0.0
      let mut im = 0.0
      let off = ch * WIN
      for k in 0..<WIN {
        let a = w * k.to_double()
        let u = traces[off + k]
        re += u * @math.cos(a)
        im -= u * @math.sin(a)
      }
      println(
        "dft \{tag} \{m} \{ch} \{re / WIN.to_double()} \{im / WIN.to_double()}",
      )
    }
  }
}

///|
fn build_bend(with_post : Bool) -> @fd.Grid raise @fd.Invalid {
  let g = @fd.Grid::new(336, 240, DT, 14)
  g.paint(1, 158, Box(184, 33), 1.0, pec=true)
  g.paint(152, 50, Box(33, 141), 1.0, pec=true)
  g.paint(152, 50, Box(183, 33), 1.0, pec=true)
  g.paint(1, 161, Box(181, 27), 1.0)
  g.paint(155, 53, Box(27, 135), 1.0)
  g.paint(155, 53, Box(180, 27), 1.0)
  if with_post {
    g.paint(164, 112, Disk(6), 4.0)
  }
  g
}

///|
fn main {
  try! ({
    let straight = @fd.Grid::new(336, 60, DT, 14)
    straight.paint(1, 16, Rails(334, 27, 1, false), 1.0, pec=true)
    measure("straight", straight, 76, 16, 274, 16, 7200)
    measure("bend", build_bend(false), 76, 160, 274, 52, 9600)
    measure("post", build_bend(true), 76, 160, 274, 52, 9600)
  })
}
