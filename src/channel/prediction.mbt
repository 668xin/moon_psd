///|
/// ZIP 预测（compression = 3）的按行 delta。
///
/// 8/16 位按样本做模加；32 位不是按 4 字节整数累加——它的每行先拆成
/// 4 个 `w` 字节平面（plane0..plane3 依次存放所有样本的同一字节），
/// 整行 `4 × w` 字节逐字节模 256 累加，最后才解交织回交错样本。

///|
/// 读大端 16 位。
fn read_u16_at(arr : Array[Byte], index : Int32) -> Int32 {
  ((arr[index].to_int() & 0xFF) << 8) | (arr[index + 1].to_int() & 0xFF)
}

///|
/// 写大端 16 位。
fn write_u16_at(arr : Array[Byte], index : Int32, value : Int32) -> Unit {
  arr[index] = ((value >> 8) & 0xFF).to_byte()
  arr[index + 1] = (value & 0xFF).to_byte()
}

///|
/// 反预测：逐行把增量还原成原始样本。
///
/// 1 位位图没有预测语义，原样返回。
fn undo_prediction(
  data : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
) -> Bytes {
  if width <= 0 || height <= 0 {
    return data
  }
  let row = row_bytes(width, depth)
  let arr = data.to_array()
  for r in 0..<height {
    let start = r * row
    match depth {
      @spec.Depth::Bit1 => ()
      @spec.Depth::Bit8 => {
        let mut i = 1
        while i < row {
          let index = start + i
          let sum = (arr[index].to_int() & 0xFF) +
            (arr[index - 1].to_int() & 0xFF)
          arr[index] = (sum & 0xFF).to_byte()
          i = i + 1
        }
      }
      @spec.Depth::Bit16 => {
        let mut i = 1
        while i < width {
          let index = start + i * 2
          let sum = read_u16_at(arr, index) + read_u16_at(arr, index - 2)
          write_u16_at(arr, index, sum & 0xFFFF)
          i = i + 1
        }
      }
      @spec.Depth::Bit32 => {
        // 存储顺序是 4 个平面，整行逐字节累加后再解交织。
        let plane : Array[Byte] = []
        let mut previous = arr[start]
        plane.push(previous)
        let mut i = 1
        while i < row {
          let index = start + i
          let sum = (arr[index].to_int() & 0xFF) + (previous.to_int() & 0xFF)
          previous = (sum & 0xFF).to_byte()
          plane.push(previous)
          i = i + 1
        }
        for col in 0..<width {
          for p in 0..<4 {
            arr[start + col * 4 + p] = plane[p * width + col]
          }
        }
      }
    }
  }
  Bytes::from_array(arr)
}

///|
/// 正向预测：把原始样本改写成「当前值 − 左邻值」，供写盘时压缩。
///
/// 与 `undo_prediction` 严格对称，逐行进行。
fn apply_prediction(
  data : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
) -> Bytes {
  if width <= 0 || height <= 0 {
    return data
  }
  let row = row_bytes(width, depth)
  let arr = data.to_array()
  for r in 0..<height {
    let start = r * row
    match depth {
      @spec.Depth::Bit1 => ()
      @spec.Depth::Bit8 => {
        let mut previous = arr[start].to_int() & 0xFF
        let mut i = 1
        while i < row {
          let index = start + i
          let current = arr[index].to_int() & 0xFF
          arr[index] = ((current - previous) & 0xFF).to_byte()
          previous = current
          i = i + 1
        }
      }
      @spec.Depth::Bit16 => {
        let mut previous = read_u16_at(arr, start)
        let mut i = 1
        while i < width {
          let index = start + i * 2
          let current = read_u16_at(arr, index)
          write_u16_at(arr, index, (current - previous) & 0xFFFF)
          previous = current
          i = i + 1
        }
      }
      @spec.Depth::Bit32 => {
        // 先把交错样本拆成 4 个平面，再整行逐字节做 delta。
        let plane : Array[Byte] = []
        for p in 0..<4 {
          for col in 0..<width {
            plane.push(arr[start + col * 4 + p])
          }
        }
        arr[start] = plane[0]
        let mut i = 1
        while i < row {
          let current = plane[i].to_int() & 0xFF
          let previous = plane[i - 1].to_int() & 0xFF
          arr[start + i] = ((current - previous) & 0xFF).to_byte()
          i = i + 1
        }
      }
    }
  }
  Bytes::from_array(arr)
}
