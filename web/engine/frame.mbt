// The display plane is separate from the solver state. No per-cell host calls.

///|
#cfg(any(target="js", target="wasm-gc"))
let plane : FixedArray[Double] = FixedArray::make(SIZE, 0.0)

///|
#cfg(any(target="js", target="wasm-gc"))
fn prepare(view : Int32) -> FixedArray[Double] {
  if view == 1 {
    return lab.power
  }
  if view == 2 {
    try! lab.grid.energy_frame(plane)
  } else if view == 3 {
    for i in 0..<SIZE {
      plane[i] = field(i % WIDTH, i / WIDTH, 3)
    }
  } else {
    try! lab.grid.snapshot(plane)
  }
  plane
}

///|
#cfg(target="wasm-gc")
extern "wasm" fn allocate() -> Int32 =
  #| (func (result i32) (memory.grow (i32.const 5)))

///|
#cfg(target="wasm-gc")
let page : Int32 = allocate()

///|
#cfg(target="wasm-gc")
extern "wasm" fn write(i : Int32, v : Double) -> Unit =
  #| (func (param i32 f64) (f32.store (local.get 0) (f32.demote_f64 (local.get 1))))

///|
#cfg(target="wasm-gc")
#export_name("frame")
pub fn frame(view : Int32) -> Int32 {
  if page < 0 {
    return -1
  }
  let base = page * 65536
  let data = prepare(view)
  for i in 0..<SIZE {
    write(base + i * 4, data[i])
  }
  base
}

///|
#cfg(target="js")
#export_name("frame")
pub fn frame(view : Int32) -> FixedArray[Double] {
  prepare(view)
}
