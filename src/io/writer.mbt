///|
/// 大端写入缓冲，与 `Reader` 对称。
///
/// 为什么不用核心库的 `Buffer`：`Buffer` 面向「逐块追加」的通用场景，
/// 而这里需要的是**对称性**——`Reader` 有 `read_u16_be`，写入端就必须有
/// `write_u16_be`，且异常行为一致（长度不足时补零而不是 panic 之外的处理）。
/// 内部用 `Array[Byte]` 而不是 `Buffer`，避免依赖 `Buffer` 里已废弃的
/// `write_bytes`（1.0 RC 提示改用 `write_bytesview`）。
pub struct Writer {
  bytes : Array[Byte]
}

///|
/// 创建空写入缓冲。
pub fn Writer::new() -> Writer {
  { bytes: [], }
}

///|
/// 已写入的字节数。
pub fn Writer::length(self : Writer) -> Int32 {
  self.bytes.length()
}

///|
/// 取出内部的 `Bytes`（复制一份，之后继续写入不影响已取出的结果）。
pub fn Writer::to_bytes(self : Writer) -> Bytes {
  Bytes::from_array(self.bytes)
}

///|
/// 写 1 字节（取低 8 位）。
pub fn Writer::write_u8(self : Writer, value : Int32) -> Unit {
  self.bytes.push((value & 0xFF).to_byte())
}

///|
/// 写 2 字节大端无符号整数（取低 16 位）。
pub fn Writer::write_u16_be(self : Writer, value : Int32) -> Unit {
  self.write_u8((value >> 8) & 0xFF)
  self.write_u8(value & 0xFF)
}

///|
/// 写 2 字节大端**有符号**整数（补码，取低 16 位）。
///
/// 主要用于写回图层计数：负数表示首个 Alpha 通道携带透明信息，
/// 这个负号是有语义的，不能当无符号截断。
pub fn Writer::write_i16_be(self : Writer, value : Int32) -> Unit {
  self.write_u16_be(value & 0xFFFF)
}

///|
/// 写 4 字节大端无符号整数（取低 32 位）。
pub fn Writer::write_u32_be(self : Writer, value : Int64) -> Unit {
  self.write_u8(((value >> 24) & 0xFF).to_int())
  self.write_u8(((value >> 16) & 0xFF).to_int())
  self.write_u8(((value >> 8) & 0xFF).to_int())
  self.write_u8((value & 0xFF).to_int())
}

///|
/// 写 4 字节大端无符号整数的 `Int32` 便捷入口。
///
/// 字段本身在规范里就是 32 位无符号，但实际取值不超过 `Int32` 正数范围
/// （画布边长、分区长度），所以这里不额外做符号扩展。
pub fn Writer::write_u32_be_i32(self : Writer, value : Int32) -> Unit {
  self.write_u32_be(value.to_int64() & 0xFFFFFFFFL)
}

///|
/// 写 8 字节大端无符号整数。PSB 的分区长度字段用这个。
pub fn Writer::write_u64_be(self : Writer, value : Int64) -> Unit {
  self.write_u32_be((value >> 32) & 0xFFFFFFFFL)
  self.write_u32_be(value & 0xFFFFFFFFL)
}

///|
/// 写 8 字节大端 IEEE 754 双精度浮点。
///
/// 描述符的 `doub` 与 `TySh` 的变换矩阵都用这个格式；与
/// `Reader::read_f64_be` 严格对称（按位重解释，不做数值换算）。
pub fn Writer::write_f64_be(self : Writer, value : Double) -> Unit {
  self.write_u64_be(value.reinterpret_as_uint64().reinterpret_as_int64())
}

///|
/// 原样写一段字节。
pub fn Writer::write_bytes(self : Writer, data : Bytes) -> Unit {
  for i in 0..<data.length() {
    self.bytes.push(data[i])
  }
}

///|
/// 补零直到长度为 `align` 的整数倍。
///
/// PSD 的两处对齐都靠它：Pascal 字符串补齐到偶数（资源块名），
/// 附加信息块补齐到 4 字节。返回实际补了多少字节。
pub fn Writer::align_to(self : Writer, align : Int32) -> Int32 {
  if align <= 0 {
    return 0
  }
  let rem = self.length() % align
  if rem == 0 {
    return 0
  }
  let pad = align - rem
  for _ in 0..<pad {
    self.write_u8(0)
  }
  pad
}

///|
/// 写 Pascal 字符串：1 字节长度 + Latin-1 内容，整体补齐到偶数。
///
/// 与 `Reader::read_pascal_string` 严格对称：空名写出来是 `00 00` 两字节。
/// 超过 255 字节的名字按规范截断（长度字段只有 1 字节，无法表达更长）。
pub fn Writer::write_pascal_string(self : Writer, s : String) -> Unit {
  let body = string_to_latin1(s)
  let len = if body.length() > 255 { 255 } else { body.length() }
  self.write_u8(len)
  for i in 0..<len {
    self.bytes.push(body[i])
  }
  if (1 + len) % 2 == 1 {
    self.write_u8(0)
  }
}

///|
/// 写 Unicode 字符串：4 字节码元计数 + UTF-16BE 码元。
///
/// 与 `Reader::read_unicode_string` 对称。含非 BMP 字符（如 emoji）时，
/// 一个字符占两个码元，所以计数取 `encode` 结果长度 / 2，不能取字符串长度。
pub fn Writer::write_unicode_string(self : Writer, s : String) -> Unit {
  let raw = @utf16.encode(s, bom=false, endianness=@utf16.Big)
  self.write_u32_be((raw.length() / 2).to_int64())
  self.write_bytes(raw)
}
