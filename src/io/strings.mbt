///|
/// 单字节编码与字符串之间的转换。
///
/// PSD 里有两类字符串，编码方式完全不同，混用会静默产生乱码：
///
/// - **Pascal 字符串**（资源块名、旧式图层名）：1 字节长度 + 单字节字符。
///   这里按 Latin-1 解释——每个字节就是一个码点，映射无损。
///   若按 UTF-8 解释，`0xE4` 这类高位字节会变成非法序列。
/// - **Unicode 字符串**（`luni`、版本信息里的宿主名）：4 字节码元计数 +
///   UTF-16BE 码元。这条路径交给核心库 `@utf16`。

///|
/// 把字节串按 Latin-1 解释为字符串（每字节一个码点）。
///
/// 对 0–255 的每个取值都有唯一且有意义的映射，因此可逆、不丢信息。
pub fn latin1_to_string(b : Bytes) -> String {
  let sb = StringBuilder()
  for i in 0..<b.length() {
    let v = b[i].to_int() & 0xFF
    match v.to_char() {
      Some(c) => sb.write_char(c)
      None => sb.write_char('?')
    }
  }
  sb.to_string()
}

///|
/// 把字符串按 Latin-1 写成字节。
///
/// 超出 `0xFF` 的码点取低 8 位——这是 PSD 单字节字段的既定语义
/// （Photoshop 本身也会这样做），不是这里引入的降级。
pub fn string_to_latin1(s : String) -> Bytes {
  let out : Array[Byte] = []
  for c in s {
    out.push((c.to_int() & 0xFF).to_byte())
  }
  Bytes::from_array(out)
}
