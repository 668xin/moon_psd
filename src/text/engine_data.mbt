///|
/// EngineData：Photoshop 文字引擎自己的标记语言。
///
/// 文本图层的排版参数（字体、字号、字距、行距、对齐、颜色）都在这里，
/// 外层是描述符里的 `EngineData` 原始字节。格式要点：
/// - 字典 `<< /Key value ... >>`，数组 `[ value ... ]`；
/// - 字符串 `(\\xfe\\xff ... )` 是带 BOM 的 UTF-16BE，`\\)`、`\\(`、`\\\\` 转义；
/// - 数字分整数与小数，另有 `true` / `false`；
/// - `>>` 之后可能跟若干 `\x00` 填充。
pub(all) enum EngineValue {
  Text(String)
  Number(Double)
  Integer(Int64)
  Boolean(Bool)
  Dictionary(EngineData)
  List(Array[EngineValue])
}

///|
/// EngineData 字典，保持文件中的键顺序。
pub struct EngineData {
  entries : Array[(String, EngineValue)]
}

///|
/// 全部键值对。
pub fn EngineData::entries(self : EngineData) -> Array[(String, EngineValue)] {
  self.entries
}

///|
/// 键值对数量。
pub fn EngineData::size(self : EngineData) -> Int32 {
  self.entries.length()
}

///|
/// 按键取值，找不到返回 `None`。
pub fn EngineData::get(self : EngineData, key : String) -> EngineValue? {
  for entry in self.entries {
    if entry.0 == key {
      return Some(entry.1)
    }
  }
  None
}

///|
/// 按路径逐层取嵌套字典的值，任一层缺失返回 `None`。
pub fn EngineData::lookup(
  self : EngineData,
  path : Array[String],
) -> EngineValue? {
  let mut current : EngineValue = Dictionary(self)
  for key in path {
    current = match current {
      Dictionary(dict) =>
        match dict.get(key) {
          Some(v) => v
          None => return None
        }
      _ => return None
    }
  }
  Some(current)
}

///|
/// 文本值。
pub fn EngineValue::as_text(self : EngineValue) -> String? {
  match self {
    Text(s) => Some(s)
    _ => None
  }
}

///|
/// 数值；整数会转成 `Double`。
pub fn EngineValue::as_number(self : EngineValue) -> Double? {
  match self {
    Number(v) => Some(v)
    Integer(v) => Some(v.to_double())
    _ => None
  }
}

///|
/// 整数值。
pub fn EngineValue::as_integer(self : EngineValue) -> Int64? {
  match self {
    Integer(v) => Some(v)
    Number(v) => Some(v.to_int64())
    _ => None
  }
}

///|
/// 布尔值。
pub fn EngineValue::as_bool(self : EngineValue) -> Bool? {
  match self {
    Boolean(v) => Some(v)
    _ => None
  }
}

///|
/// 嵌套字典。
pub fn EngineValue::as_dictionary(self : EngineValue) -> EngineData? {
  match self {
    Dictionary(d) => Some(d)
    _ => None
  }
}

///|
/// 数组。
pub fn EngineValue::as_list(self : EngineValue) -> Array[EngineValue]? {
  match self {
    List(items) => Some(items)
    _ => None
  }
}

///|
/// 字典里某个键的文本值。
pub fn EngineData::text_value(self : EngineData, key : String) -> String? {
  match self.get(key) {
    Some(v) => v.as_text()
    None => None
  }
}

///|
/// 字典里某个键的数值。
pub fn EngineData::number_value(self : EngineData, key : String) -> Double? {
  match self.get(key) {
    Some(v) => v.as_number()
    None => None
  }
}

///|
/// 字典里某个键的数值数组（颜色、变换等常用）。
pub fn EngineData::numbers(self : EngineData, key : String) -> Array[Double]? {
  match self.get(key) {
    Some(List(items)) => {
      let out : Array[Double] = []
      for item in items {
        match item.as_number() {
          Some(v) => out.push(v)
          None => return None
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
/// 解析一份 EngineData，根节点必须是字典。
pub fn EngineData::parse(data : Bytes) -> Result[EngineData, @error.PsdError] {
  let cur = { data, pos: 0, }
  skip_space(cur)
  let value = match parse_engine_value(cur, 0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match value {
    Dictionary(dict) => Ok(dict)
    _ => Err(malformed("根节点不是字典"))
  }
}

///|
priv struct Cursor {
  data : Bytes
  mut pos : Int32
}

///|
fn malformed(message : String) -> @error.PsdError {
  @error.PsdError::Malformed("engine data: \{message}")
}

///|
fn Cursor::byte(self : Cursor, offset : Int32) -> Int32 {
  let index = self.pos + offset
  if index < 0 || index >= self.data.length() {
    -1
  } else {
    self.data[index].to_int()
  }
}

///|
fn Cursor::starts_with(self : Cursor, text : String) -> Bool {
  let bytes = @io.string_to_latin1(text)
  if self.pos + bytes.length() > self.data.length() {
    return false
  }
  for i in 0..<bytes.length() {
    if self.data[self.pos + i] != bytes[i] {
      return false
    }
  }
  true
}

///|
fn skip_space(cur : Cursor) -> Unit {
  while cur.pos < cur.data.length() {
    let c = cur.byte(0)
    if c == 32 || c == 10 || c == 13 || c == 9 {
      cur.pos += 1
    } else {
      break
    }
  }
}

///|
fn is_delimiter(c : Int32) -> Bool {
  c == 32 ||
  c == 10 ||
  c == 13 ||
  c == 9 ||
  c == 93 ||
  c == 62 ||
  c == 41 ||
  c == 40 ||
  c == 47 ||
  c == 91
}

///|
/// 解析一个值：字典、数组、字符串、布尔或数字。
fn parse_engine_value(
  cur : Cursor,
  depth : Int32,
) -> Result[EngineValue, @error.PsdError] {
  if depth > 64 {
    return Err(malformed("嵌套过深"))
  }
  skip_space(cur)
  let first = cur.byte(0)
  if first == 60 && cur.byte(1) == 60 {
    cur.pos += 2
    let entries : Array[(String, EngineValue)] = []
    while true {
      skip_space(cur)
      if cur.byte(0) == 62 && cur.byte(1) == 62 {
        cur.pos += 2
        skip_nulls(cur)
        break
      }
      if cur.byte(0) != 47 {
        return Err(malformed("字典缺少属性名"))
      }
      cur.pos += 1
      let key = read_name(cur)
      let value = match parse_engine_value(cur, depth + 1) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      entries.push((key, value))
    }
    Ok(Dictionary({ entries, }))
  } else if first == 91 {
    cur.pos += 1
    let items : Array[EngineValue] = []
    while true {
      skip_space(cur)
      if cur.pos >= cur.data.length() {
        return Err(malformed("数组未闭合"))
      }
      if cur.byte(0) == 93 {
        cur.pos += 1
        break
      }
      let item = match parse_engine_value(cur, depth + 1) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      items.push(item)
    }
    Ok(List(items))
  } else if first == 40 {
    parse_string(cur)
  } else {
    parse_atom(cur)
  }
}

///|
/// 读属性名（`/` 之后、分隔符之前）。
fn read_name(cur : Cursor) -> String {
  let start = cur.pos
  while cur.pos < cur.data.length() && !is_delimiter(cur.byte(0)) {
    cur.pos += 1
  }
  @io.latin1_to_string(cur.data[start:cur.pos].to_owned())
}

///|
/// 读 UTF-16 或 ASCII 字符串（已消费左括号）。
fn parse_string(cur : Cursor) -> Result[EngineValue, @error.PsdError] {
  cur.pos += 1
  let start = cur.pos
  let utf16 = cur.byte(0) == 254 && cur.byte(1) == 255
  let mut end = cur.data.length()
  let mut p = start
  while p < cur.data.length() {
    if cur.data[p].to_int() == 41 {
      // 转义形式：ASCII 的 `\)`，或 UTF-16 的 `00 5C 00 29`。
      let escaped = (p > 0 && cur.data[p - 1].to_int() == 92) ||
        (
          p >= 2 &&
          cur.data[p - 1].to_int() == 0 &&
          cur.data[p - 2].to_int() == 92
        )
      if !escaped {
        end = p
        break
      }
    }
    p += 1
  }
  if end >= cur.data.length() {
    return Err(malformed("字符串未闭合"))
  }
  let raw = cur.data[start:end]
  cur.pos = end + 1
  if utf16 {
    let text = @utf16.decode_lossy(
      raw[:],
      ignore_bom=true,
      endianness=@utf16.Big,
    )
    Ok(Text(unescape(text)))
  } else {
    Ok(Text(unescape(@io.latin1_to_string(raw.to_owned()))))
  }
}

///|
/// 读数字或布尔（未知的 `(abc)` 标签会走字符串分支）。
fn parse_atom(cur : Cursor) -> Result[EngineValue, @error.PsdError] {
  if cur.starts_with("true") {
    cur.pos += 4
    return Ok(Boolean(true))
  }
  if cur.starts_with("false") {
    cur.pos += 5
    return Ok(Boolean(false))
  }
  let start = cur.pos
  while cur.pos < cur.data.length() && !is_delimiter(cur.byte(0)) {
    cur.pos += 1
  }
  if cur.pos == start {
    return Err(malformed("空记号 at \{start}"))
  }
  let token = @io.latin1_to_string(cur.data[start:cur.pos].to_owned())
  match parse_number(token) {
    Some(v) =>
      if token.contains(".") {
        Ok(Number(v))
      } else {
        Ok(Integer(v.to_int64()))
      }
    None => Err(malformed("无法解析的记号 \{token}"))
  }
}

///|
/// 手写小数解析，避免依赖浮点字符串 API。
fn parse_number(text : String) -> Double? {
  let chars = text.to_array()
  let length = chars.length()
  let mut i = 0
  let mut sign = 1.0
  if i < length && chars[i] == '-' {
    sign = -1.0
    i += 1
  }
  let mut value = 0.0
  let mut digits = false
  while i < length && chars[i] >= '0' && chars[i] <= '9' {
    value = value * 10.0 + (chars[i].to_int() - '0'.to_int()).to_double()
    i += 1
    digits = true
  }
  if i < length && chars[i] == '.' {
    i += 1
    let mut scale = 0.1
    while i < length && chars[i] >= '0' && chars[i] <= '9' {
      value += (chars[i].to_int() - '0'.to_int()).to_double() * scale
      scale *= 0.1
      i += 1
      digits = true
    }
  }
  if !digits || i != length {
    None
  } else {
    Some(sign * value)
  }
}

///|
/// 还原 `\\)`、`\\(`、`\\\\` 三种转义。
fn unescape(text : String) -> String {
  if !text.contains("\\") {
    return text
  }
  let chars = text.to_array()
  let out = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '\\' && i + 1 < chars.length() {
      let next = chars[i + 1]
      if next == '(' || next == ')' || next == '\\' {
        out.write_char(next)
        i += 2
        continue
      }
    }
    out.write_char(c)
    i += 1
  }
  out.to_string()
}

///|
/// 跳过 `>>` 之后可能出现的 NUL 填充。
fn skip_nulls(cur : Cursor) -> Unit {
  while cur.pos < cur.data.length() && cur.data[cur.pos].to_int() == 0 {
    cur.pos += 1
  }
}
