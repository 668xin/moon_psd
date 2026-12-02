///|
/// 色彩模式数据分区（文件头之后的第一个分区）。
///
/// 规范里这个分区只有两种模式会填内容：
///
/// - **Indexed（2）**：768 字节调色板 = 256 色 × (R, G, B)。
/// - **Duotone（8）**：双色套印参数。
///
/// 但实测发现第三种情况：`32bit.psd` 是 RGB 模式，这个分区却有 74 字节，
/// 内容以 `hdrt` 开头——是 Photoshop 的版本化描述符（descriptor），
/// 而不是规范描述的 16 字节双色参数。所以这里**不猜测性解析双色参数**：
/// 结构不是规范写的样子时保留原始字节原样透传，等写盘时逐字节还原。
///
/// 这类「规范没写、真实文件里有」的情况，宁可透传也不要硬套一个错的解读——
/// 硬套的结果是写回时悄悄改掉用户的文件。
pub struct ColorModeData {
  raw : Bytes
}

///|
/// 从分区字节构造。不校验内容，因为合法内容不止一种形态。
pub fn ColorModeData::parse(data : Bytes) -> ColorModeData {
  { raw: data, }
}

///|
/// 空分区（多数 RGB / CMYK 文件都是这种）。
pub fn ColorModeData::empty() -> ColorModeData {
  { raw: b"", }
}

///|
/// 原始字节。
pub fn ColorModeData::raw(self : ColorModeData) -> Bytes {
  self.raw
}

///|
/// 字节数。
pub fn ColorModeData::length(self : ColorModeData) -> Int32 {
  self.raw.length()
}

///|
/// 是否为空。
pub fn ColorModeData::is_empty(self : ColorModeData) -> Bool {
  self.raw.length() == 0
}

///|
/// 是否是标准 Indexed 调色板。
///
/// 判据是长度恰为 768——规范只定义了 256 色一种情形，
/// 其他长度（如实测的 74 字节）说明不是调色板。
pub fn ColorModeData::is_indexed_palette(self : ColorModeData) -> Bool {
  self.raw.length() == 768
}

///|
/// 解析 256 色调色板。长度不是 768 时返回 `None`。
///
/// 每项 3 字节，顺序是 R、G、B，没有 Alpha。
pub fn ColorModeData::palette(self : ColorModeData) -> Array[RgbColor]? {
  if self.raw.length() != 768 {
    return None
  }
  let out : Array[RgbColor] = []
  let cur = @io.Reader::new(self.raw)
  for _ in 0..<256 {
    let r = match cur.read_u8_int() {
      None => return None
      Some(v) => v
    }
    let g = match cur.read_u8_int() {
      None => return None
      Some(v) => v
    }
    let b = match cur.read_u8_int() {
      None => return None
      Some(v) => v
    }
    out.push({ r, g, b, })
  }
  Some(out)
}

///|
/// 手写 Show：摘要。Indexed 时报出色数，否则报字节数。
pub impl Show for ColorModeData with fn output(self, logger) {
  if self.is_indexed_palette() {
    logger.write_string("indexed palette, 256 colors")
  } else if self.is_empty() {
    logger.write_string("empty")
  } else {
    logger.write_string("\{self.raw.length()} opaque byte(s)")
  }
}

///|
/// 调色板中的一种颜色（0–255 每通道）。
pub struct RgbColor {
  r : Int32
  g : Int32
  b : Int32
}

///|
/// 构造一种颜色。1.0 RC 下结构体字面量不能跨包构造，统一走这个入口。
pub fn RgbColor::new(r : Int32, g : Int32, b : Int32) -> RgbColor {
  { r, g, b, }
}

///|
/// 转成 `#rrggbb` 十六进制表示，便于调试输出。
pub fn RgbColor::to_hex(self : RgbColor) -> String {
  let sb = StringBuilder()
  sb.write_char('#')
  write_hex_byte(sb, self.r)
  write_hex_byte(sb, self.g)
  write_hex_byte(sb, self.b)
  sb.to_string()
}

///|
/// 手写 Show：`#rrggbb`。
pub impl Show for RgbColor with fn output(self, logger) {
  logger.write_string(self.to_hex())
}

///|
/// 向缓冲写一个字节的两位十六进制小写形式。
fn write_hex_byte(sb : StringBuilder, value : Int32) -> Unit {
  let v = value & 0xFF
  sb.write_char(hex_digit(v / 16))
  sb.write_char(hex_digit(v % 16))
}

///|
/// 0–15 映射到 `0`–`9` / `a`–`f`。
fn hex_digit(v : Int32) -> Char {
  if v < 10 {
    match (v + 48).to_char() {
      Some(c) => c
      None => '?'
    }
  } else {
    match (v + 87).to_char() {
      Some(c) => c
      None => '?'
    }
  }
}
