///|
/// ZIP 预测（compression = 3）的按行 delta。
///
/// 预测只跨行内左邻：每一行第一个样本保持原值，其余样本存的是
/// 「当前值 − 左邻值」。还原时必须逐行、按样本位宽做模加，
/// 不能把 16/32 位样本拆成独立字节相加——那样会丢掉字节间进位。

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
/// 读大端 32 位。
fn read_u32_at(arr : Array[Byte], index : Int32) -> Int64 {
  ((arr[index].to_int() & 0xFF).to_int64() << 24) |
  ((arr[index + 1].to_int() & 0xFF).to_int64() << 16) |
  ((arr[index + 2].to_int() & 0xFF).to_int64() << 8) |
  (arr[index + 3].to_int() & 0xFF).to_int64()
}

///|
/// 写大端 32 位。
fn write_u32_at(arr : Array[Byte], index : Int32, value : Int64) -> Unit {
  arr[index] = ((value >> 24) & 0xFFL).to_int().to_byte()
  arr[index + 1] = ((value >> 16) & 0xFFL).to_int().to_byte()
  arr[index + 2] = ((value >> 8) & 0xFFL).to_int().to_byte()
  arr[index + 3] = (value & 0xFFL).to_int().to_byte()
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
        let mut i = 1
        while i < width {
          let index = start + i * 4
          let sum = read_u32_at(arr, index) + read_u32_at(arr, index - 4)
          write_u32_at(arr, index, sum & 0xFFFFFFFFL)
          i = i + 1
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
        let mut previous = read_u32_at(arr, start)
        let mut i = 1
        while i < width {
          let index = start + i * 4
          let current = read_u32_at(arr, index)
          write_u32_at(arr, index, (current - previous) & 0xFFFFFFFFL)
          previous = current
          i = i + 1
        }
      }
    }
  }
  Bytes::from_array(arr)
}
