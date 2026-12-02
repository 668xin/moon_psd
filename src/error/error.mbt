///|
/// 解析阶段的统一错误类型。
///
/// 设计原则：**每个变体都带定位信息**。二进制格式出错时，
/// 「第 1234 字节处声明长度 5000，但只剩 120 字节」比「解析失败」有用得多，
/// 也是上层 `validate` 能直接拼出可读诊断的前提。
///
/// 这一层是依赖图的另一个叶子（与 `spec` 并列），只放类型不放逻辑。
#derive(Debug, Eq)
pub(all) enum PsdError {
  /// 数据不足。参数依次为：出错偏移、需要的字节数、实际剩余字节数。
  UnexpectedEof(Int32, Int32, Int32)
  /// 文件签名不是 `8BPS`。参数为实际读到的 4 字节。
  BadSignature(Bytes)
  /// 版本号既不是 1（PSD）也不是 2（PSB）。
  UnsupportedVersion(Int32)
  /// 字段取值超出规范允许范围。参数依次为：字段名、取值。
  InvalidValue(String, Int64)
  /// 分区声明的长度超过文件剩余数据。参数依次为：分区名、声明长度、可用长度。
  TruncatedSection(String, Int64, Int64)
  /// 资源块签名既不是 `8BIM` 也不是 `8B64`。参数依次为：绝对偏移、读到的 4 字节。
  BadResourceSignature(Int64, Bytes)
  /// 结构内部自相矛盾，例如长度字段与内容长度不一致。
  Malformed(String)
}

///|
/// 手写 Show：1.0 RC 的 `inspect()` 依赖 `Show`，`derive(Show)` 已废弃。
///
/// 输出直接是给人看的诊断文案，测试里可以按这个文案断言。
pub impl Show for PsdError with fn output(self, logger) {
  match self {
    UnexpectedEof(offset, need, have) =>
      logger.write_string(
        "unexpected end of data at offset \{offset}: need \{need} byte(s), \{have} available",
      )
    BadSignature(got) =>
      logger.write_string("bad signature: expected 8BPS, got \{hex(got)}")
    UnsupportedVersion(v) =>
      logger.write_string(
        "unsupported version \{v}: expected 1 (PSD) or 2 (PSB)",
      )
    InvalidValue(field, value) =>
      logger.write_string("invalid value for \{field}: \{value}")
    TruncatedSection(name, declared, available) =>
      logger.write_string(
        "section \{name} declares \{declared} byte(s) but only \{available} remain",
      )
    BadResourceSignature(offset, got) =>
      logger.write_string(
        "bad image resource signature at offset \{offset}: expected 8BIM or 8B64, got \{hex(got)}",
      )
    Malformed(message) => logger.write_string("malformed structure: \{message}")
  }
}

///|
/// 把字节串按十六进制小写形式打印，用于错误信息里的「读到了什么」。
///
/// 只用于诊断输出，不追求性能。
fn hex(b : Bytes) -> String {
  let sb = StringBuilder()
  for i in 0..<b.length() {
    let v = b[i].to_int() & 0xFF
    sb.write_char(digit(v / 16))
    sb.write_char(digit(v % 16))
  }
  sb.to_string()
}

///|
/// 0–15 映射到 `0`–`9` / `a`–`f`。
fn digit(v : Int32) -> Char {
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
