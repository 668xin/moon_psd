///|
/// 描述符的序列化（`descriptor.mbt` 的反方向）。
///
/// 只覆盖写盘真正需要的值类型：文本、数值、整数、布尔、原始字节、
/// 嵌套描述符与列表。引用类条目（`prop` / `Enmr` / `rele`）只用于读，
/// 这里不提供构造入口，避免写出半成品。

///|
/// 新建一个空描述符。`class_id` 为 4 字符类 ID（如 `null`、`TySh`）。
pub fn Descriptor::new(class_id : String) -> Descriptor {
  { class_id, entries: [], }
}

///|
/// 追加或覆盖一个文本条目。
pub fn Descriptor::put_text(
  self : Descriptor,
  key : String,
  value : String,
) -> Unit {
  self.put(key, DescriptorValue::Text(value))
}

///|
/// 追加或覆盖一个浮点条目。
pub fn Descriptor::put_number(
  self : Descriptor,
  key : String,
  value : Double,
) -> Unit {
  self.put(key, DescriptorValue::Number(value))
}

///|
/// 追加或覆盖一个整数条目。
pub fn Descriptor::put_integer(
  self : Descriptor,
  key : String,
  value : Int32,
) -> Unit {
  self.put(key, DescriptorValue::Integer(value.to_int64()))
}

///|
/// 追加或覆盖一个布尔条目。
pub fn Descriptor::put_bool(
  self : Descriptor,
  key : String,
  value : Bool,
) -> Unit {
  self.put(key, DescriptorValue::Boolean(value))
}

///|
/// 追加或覆盖一个原始字节条目（写成 `tdta`）。
pub fn Descriptor::put_raw(
  self : Descriptor,
  key : String,
  value : Bytes,
) -> Unit {
  self.put(key, DescriptorValue::Raw(value))
}

///|
/// 追加或覆盖一个嵌套描述符条目。
pub fn Descriptor::put_descriptor(
  self : Descriptor,
  key : String,
  value : Descriptor,
) -> Unit {
  self.put(key, DescriptorValue::Nested(value))
}

///|
/// 追加或覆盖一个列表条目。
pub fn Descriptor::put_items(
  self : Descriptor,
  key : String,
  value : Array[DescriptorValue],
) -> Unit {
  self.put(key, DescriptorValue::Items(value))
}

///|
fn Descriptor::put(
  self : Descriptor,
  key : String,
  value : DescriptorValue,
) -> Unit {
  for i in 0..<self.entries.length() {
    if self.entries[i].0 == key {
      self.entries[i] = (key, value)
      return
    }
  }
  self.entries.push((key, value))
}

///|
/// 序列化带 4 字节版本号的描述符块（`TySh` / `vscg` 使用）。
pub fn DescriptorBlock::to_bytes(
  version : Int32,
  descriptor : Descriptor,
) -> Bytes {
  let w = @io.Writer::new()
  w.write_u32_be_i32(version)
  write_descriptor(w, descriptor)
  w.to_bytes()
}

///|
/// 序列化描述符本体（不含版本号）。
pub fn Descriptor::to_bytes(self : Descriptor) -> Bytes {
  let w = @io.Writer::new()
  write_descriptor(w, self)
  w.to_bytes()
}

///|
/// 名称（UTF-16 + NUL）+ 类 ID + 条目数 + 条目。
fn write_descriptor(w : @io.Writer, descriptor : Descriptor) -> Unit {
  w.write_unicode_string("\u{0000}")
  write_key(w, descriptor.class_id)
  w.write_u32_be_i32(descriptor.entries.length())
  for entry in descriptor.entries {
    write_key(w, entry.0)
    write_value(w, entry.1)
  }
}

///|
/// 键：4 字节长度 + 内容。写 4 字符键时用规范里的紧凑形式（长度 0），
/// 其它长度按实际长度写。
fn write_key(w : @io.Writer, key : String) -> Unit {
  let raw = @io.string_to_latin1(key)
  if raw.length() == 4 {
    w.write_u32_be(0L)
    w.write_bytes(raw)
  } else {
    w.write_u32_be_i32(raw.length())
    w.write_bytes(raw)
  }
}

///|
/// 值：4 字节 OSType + 内容。
fn write_value(w : @io.Writer, value : DescriptorValue) -> Unit {
  match value {
    Text(s) => {
      w.write_bytes(b"TEXT")
      w.write_unicode_string("\{s}\u{0000}")
    }
    Number(v) => {
      w.write_bytes(b"doub")
      w.write_f64_be(v)
    }
    Integer(v) => {
      w.write_bytes(b"long")
      w.write_u32_be(v & 0xFFFFFFFFL)
    }
    Boolean(v) => {
      w.write_bytes(b"bool")
      w.write_u8(if v { 1 } else { 0 })
    }
    Raw(b) => {
      w.write_bytes(b"tdta")
      w.write_u32_be_i32(b.length())
      w.write_bytes(b)
    }
    Nested(d) => {
      w.write_bytes(b"Objc")
      write_descriptor(w, d)
    }
    Items(items) => {
      w.write_bytes(b"VlLs")
      w.write_u32_be_i32(items.length())
      for item in items {
        write_value(w, item)
      }
    }
    Empty => w.write_bytes(b"null")
  }
}
