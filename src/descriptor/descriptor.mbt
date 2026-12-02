///|
/// Adobe 描述符（Descriptor）的通用解析。
///
/// 描述符是 PSD 里除图层记录之外的另一种序列化协议：文字图层（`TySh`）、
/// 矢量描边（`vscg`）、图层样式、智能对象等都以它承载数据。
/// 这里只做「读」和按需取值，不做写回，因此值类型比 psd-tools 精简。
///
/// 结构要点：
/// - 描述符 = 名称（UTF-16）+ 类 ID（4 字节键）+ 条目数 + 条目；
/// - 每个条目 = 键 + 4 字节 OSType + 值，值可能是嵌套描述符或列表；
/// - 键的长度字段为 0 时表示「紧凑键」，后面固定跟 4 字节。

///|
/// 描述符值。`Empty` 用于引用类条目：它们必须按格式消费字节，但对读图层没有意义。
pub(all) enum DescriptorValue {
  Text(String)
  Number(Double)
  Integer(Int64)
  Boolean(Bool)
  Raw(Bytes)
  Nested(Descriptor)
  Items(Array[DescriptorValue])
  Empty
}

///|
/// 一个描述符：类 ID 加有序键值对。
pub struct Descriptor {
  class_id : String
  entries : Array[(String, DescriptorValue)]
}

///|
/// 带 4 字节版本号的描述符块（`TySh`、`vscg` 等使用）。
pub struct DescriptorBlock {
  version : Int32
  descriptor : Descriptor
}

///|
/// 类 ID（例如 `TySh`、`null`）。
pub fn Descriptor::class_id(self : Descriptor) -> String {
  self.class_id
}

///|
/// 全部键值对，保持文件中的顺序。
pub fn Descriptor::entries(
  self : Descriptor,
) -> Array[(String, DescriptorValue)] {
  self.entries
}

///|
/// 按键取值，找不到返回 `None`。
pub fn Descriptor::get(self : Descriptor, key : String) -> DescriptorValue? {
  for entry in self.entries {
    if entry.0 == key {
      return Some(entry.1)
    }
  }
  None
}

///|
/// 文本值；类型不符返回 `None`。
pub fn DescriptorValue::as_text(self : DescriptorValue) -> String? {
  match self {
    Text(s) => Some(s)
    _ => None
  }
}

///|
/// 数值（含单位浮点）；`Integer` 会转成 `Double`。
pub fn DescriptorValue::as_number(self : DescriptorValue) -> Double? {
  match self {
    Number(v) => Some(v)
    Integer(v) => Some(v.to_double())
    _ => None
  }
}

///|
/// 布尔值。
pub fn DescriptorValue::as_bool(self : DescriptorValue) -> Bool? {
  match self {
    Boolean(v) => Some(v)
    _ => None
  }
}

///|
/// 原始字节（`tdta` / `alis`）。`TySh` 的 EngineData 就藏在这里。
pub fn DescriptorValue::as_raw(self : DescriptorValue) -> Bytes? {
  match self {
    Raw(b) => Some(b)
    _ => None
  }
}

///|
/// 嵌套描述符。
pub fn DescriptorValue::as_descriptor(self : DescriptorValue) -> Descriptor? {
  match self {
    Nested(d) => Some(d)
    _ => None
  }
}

///|
/// 列表值。
pub fn DescriptorValue::as_items(
  self : DescriptorValue,
) -> Array[DescriptorValue]? {
  match self {
    Items(items) => Some(items)
    _ => None
  }
}

///|
/// 解析带版本号的描述符块。
pub fn DescriptorBlock::parse(
  data : Bytes,
) -> Result[DescriptorBlock, @error.PsdError] {
  DescriptorBlock::read(@io.Reader::new(data))
}

///|
/// 从共享游标读带版本号的描述符块，读完游标停在块末尾。
pub fn DescriptorBlock::read(
  cur : @io.Reader,
) -> Result[DescriptorBlock, @error.PsdError] {
  let version = match cur.read_u32_be_i32() {
    None => return Err(malformed("块过短，缺版本号"))
    Some(v) => v
  }
  let descriptor = match parse_descriptor(cur, 0) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok({ version, descriptor, })
}

///|
/// 从共享游标读描述符本体（没有版本号前缀，供 `vscg` 使用）。
pub fn Descriptor::read(
  cur : @io.Reader,
) -> Result[Descriptor, @error.PsdError] {
  parse_descriptor(cur, 0)
}

///|
/// 从指定的字节偏移开始解析描述符本体（跳过版本号或 4 字节键）。
pub fn Descriptor::parse_at(
  data : Bytes,
  start : Int32,
) -> Result[Descriptor, @error.PsdError] {
  let cur = @io.Reader::new(data)
  if !cur.skip(start) {
    return Err(malformed("偏移越界"))
  }
  parse_descriptor(cur, 0)
}

///|
/// 版本号。
pub fn DescriptorBlock::version(self : DescriptorBlock) -> Int32 {
  self.version
}

///|
/// 块内的描述符本体。
pub fn DescriptorBlock::descriptor(self : DescriptorBlock) -> Descriptor {
  self.descriptor
}

///|
fn malformed(message : String) -> @error.PsdError {
  @error.PsdError::Malformed("descriptor: \{message}")
}

///|
/// 解析一个描述符：名称、类 ID、条目数、条目列表。
fn parse_descriptor(
  cur : @io.Reader,
  depth : Int32,
) -> Result[Descriptor, @error.PsdError] {
  if depth > 32 {
    return Err(malformed("嵌套过深"))
  }
  let _name = match read_unicode(cur) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let class_id = match read_key(cur) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let count = match read_count(cur, "条目数") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let entries : Array[(String, DescriptorValue)] = []
  for _ in 0..<count {
    let key = match read_key(cur) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let value = match parse_value(cur, depth) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    entries.push((key, value))
  }
  Ok({ class_id, entries, })
}

///|
/// 解析一个「4 字节 OSType + 值」的值。
fn parse_value(
  cur : @io.Reader,
  depth : Int32,
) -> Result[DescriptorValue, @error.PsdError] {
  if depth > 32 {
    return Err(malformed("值嵌套过深"))
  }
  let code = match cur.read_bytes(4) {
    None => return Err(malformed("缺 OSType"))
    Some(b) => @io.latin1_to_string(b)
  }
  match code {
    "Objc" | "GlbO" =>
      match parse_descriptor(cur, depth + 1) {
        Ok(v) => Ok(Nested(v))
        Err(e) => Err(e)
      }
    "VlLs" | "ObAr" => {
      let count = match read_count(cur, "列表长度") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let items : Array[DescriptorValue] = []
      for _ in 0..<count {
        match parse_value(cur, depth + 1) {
          Ok(v) => items.push(v)
          Err(e) => return Err(e)
        }
      }
      Ok(Items(items))
    }
    "doub" =>
      match read_f64(cur) {
        Ok(v) => Ok(Number(v))
        Err(e) => Err(e)
      }
    "UntF" => {
      match skip_bytes(cur, 4, "单位") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match read_f64(cur) {
        Ok(v) => Ok(Number(v))
        Err(e) => Err(e)
      }
    }
    "UnFl" => {
      match skip_bytes(cur, 4, "单位") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      let count = match read_count(cur, "单位浮点长度") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let values : Array[DescriptorValue] = []
      for _ in 0..<count {
        match read_f64(cur) {
          Ok(v) => values.push(Number(v))
          Err(e) => return Err(e)
        }
      }
      Ok(Items(values))
    }
    "TEXT" =>
      match read_unicode(cur) {
        Ok(v) => Ok(Text(v))
        Err(e) => Err(e)
      }
    "enum" => {
      match read_key(cur) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match read_key(cur) {
        Ok(v) => Ok(Text(v))
        Err(e) => Err(e)
      }
    }
    "long" => {
      let v = match cur.read_i32_be() {
        None => return Err(malformed("缺整数"))
        Some(v) => v
      }
      Ok(Integer(v.to_int64()))
    }
    "comp" => {
      let v = match cur.read_u64_be() {
        None => return Err(malformed("缺长整数"))
        Some(v) => v
      }
      Ok(Integer(v))
    }
    "bool" => {
      let v = match cur.read_u8_int() {
        None => return Err(malformed("缺布尔值"))
        Some(v) => v
      }
      Ok(Boolean(v != 0))
    }
    "type" | "GlbC" | "Clss" =>
      match read_key(cur) {
        Ok(v) => Ok(Text(v))
        Err(e) => Err(e)
      }
    "alis" | "tdta" | "Pth " =>
      match read_block(cur) {
        Ok(v) => Ok(Raw(v))
        Err(e) => Err(e)
      }
    // 引用类条目：消费字节即可，暂不对外暴露。
    "prop" => {
      match skip_unicode(cur) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "类 ID") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "键") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      Ok(Empty)
    }
    "Enmr" => {
      match skip_unicode(cur) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "类 ID") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "类型 ID") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "枚举值") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      Ok(Empty)
    }
    "rele" => {
      match skip_unicode(cur) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "类 ID") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_bytes(cur, 4, "偏移") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      Ok(Empty)
    }
    "Idnt" | "indx" =>
      match skip_bytes(cur, 4, "标识") {
        Ok(_) => Ok(Empty)
        Err(e) => Err(e)
      }
    "name" => {
      match skip_bytes(cur, 4, "类 ID") {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match skip_unicode(cur) {
        Ok(_) => Ok(Empty)
        Err(e) => Err(e)
      }
    }
    _ => Err(malformed("未知 OSType \{code}"))
  }
}

///|
/// 读 UTF-16 字符串并去掉结尾的 NUL（描述符字符串按惯例以 NUL 收尾）。
fn read_unicode(cur : @io.Reader) -> Result[String, @error.PsdError] {
  match cur.read_unicode_string() {
    None => Err(malformed("字符串越界"))
    Some(s) => Ok(strip_nulls(s))
  }
}

///|
fn skip_unicode(cur : @io.Reader) -> Result[Unit, @error.PsdError] {
  match read_unicode(cur) {
    Ok(_) => Ok(())
    Err(e) => Err(e)
  }
}

///|
/// 读键：长度为 0 表示紧凑键，固定跟 4 字节。
fn read_key(cur : @io.Reader) -> Result[String, @error.PsdError] {
  let length = match cur.read_u32_be_i32() {
    None => return Err(malformed("缺键长度"))
    Some(v) => v
  }
  let size = if length == 0 {
    4
  } else if length > 0 && length < 4096 {
    length
  } else {
    return Err(malformed("键长度异常 \{length}"))
  }
  match cur.read_bytes(size) {
    None => Err(malformed("键越界"))
    Some(b) => Ok(@io.latin1_to_string(b))
  }
}

///|
/// 读 4 字节长度 + 数据。
fn read_block(cur : @io.Reader) -> Result[Bytes, @error.PsdError] {
  let length = match read_count(cur, "字节块长度") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match cur.read_bytes(length) {
    None => Err(malformed("字节块越界"))
    Some(b) => Ok(b)
  }
}

///|
/// 读非负 u32 计数，并做上限保护，避免损坏文件触发巨量分配。
fn read_count(
  cur : @io.Reader,
  what : String,
) -> Result[Int32, @error.PsdError] {
  let value = match cur.read_u32_be_i32() {
    None => return Err(malformed("缺\{what}"))
    Some(v) => v
  }
  if value < 0 || value > 1_000_000 {
    return Err(malformed("\{what}异常 \{value}"))
  }
  Ok(value)
}

///|
fn read_f64(cur : @io.Reader) -> Result[Double, @error.PsdError] {
  match cur.read_f64_be() {
    None => Err(malformed("缺双精度数"))
    Some(v) => Ok(v)
  }
}

///|
fn skip_bytes(
  cur : @io.Reader,
  n : Int32,
  what : String,
) -> Result[Unit, @error.PsdError] {
  if cur.skip(n) {
    Ok(())
  } else {
    Err(malformed("缺\{what}"))
  }
}

///|
/// 去掉字符串里的 NUL 字符。
fn strip_nulls(s : String) -> String {
  if !s.contains("\u{0000}") {
    return s
  }
  let out = StringBuilder()
  for c in s {
    if c != '\u{0000}' {
      out.write_char(c)
    }
  }
  out.to_string()
}
