///|
/// 描述符解析测试：手工拼一段包含文本、浮点、整数、嵌套、列表与字节块的数据。

///|
fn compact_key(w : @io.Writer, key : String) -> Unit {
  w.write_u32_be(0L)
  w.write_bytes(@io.string_to_latin1(key))
}

///|
fn text_value(w : @io.Writer, s : String) -> Unit {
  w.write_bytes(b"TEXT")
  w.write_unicode_string(s + "\u{0000}")
}

///|
fn descriptor_body(w : @io.Writer, count : Int64) -> Unit {
  w.write_unicode_string("\u{0000}")
  w.write_u32_be(0L)
  w.write_bytes(b"null")
  w.write_u32_be(count)
  compact_key(w, "Text")
  text_value(w, "hello")
  compact_key(w, "num ")
  w.write_bytes(b"doub")
  w.write_bytes(b"\x3f\xf8\x00\x00\x00\x00\x00\x00")
  compact_key(w, "long")
  w.write_bytes(b"long")
  w.write_u32_be_i32(42)
  compact_key(w, "data")
  w.write_bytes(b"tdta")
  w.write_u32_be(3L)
  w.write_bytes(b"abc")
}

///|
fn nested_body(w : @io.Writer) -> Unit {
  w.write_unicode_string("\u{0000}")
  w.write_u32_be(0L)
  w.write_bytes(b"null")
  w.write_u32_be(1L)
  compact_key(w, "list")
  w.write_bytes(b"VlLs")
  w.write_u32_be(2L)
  w.write_bytes(b"long")
  w.write_u32_be_i32(7)
  w.write_bytes(b"long")
  w.write_u32_be_i32(9)
}

///|
test "descriptor/values" {
  let w = @io.Writer::new()
  w.write_u32_be(16L)
  descriptor_body(w, 5L)
  compact_key(w, "obj ")
  w.write_bytes(b"Objc")
  nested_body(w)
  let block = @descriptor.DescriptorBlock::parse(w.to_bytes())
  let data = match block {
    Ok(v) => v
    Err(_) => abort("parse failed")
  }
  assert_eq(data.version(), 16)
  let map = data.descriptor()
  assert_eq(map.class_id(), "null")
  assert_eq(map.get("Text").unwrap().as_text(), Some("hello"))
  assert_eq(map.get("num ").unwrap().as_number(), Some(1.5))
  assert_eq(map.get("long").unwrap().as_number(), Some(42.0))
  assert_eq(map.get("data").unwrap().as_raw(), Some(b"abc"))
  let nested = map.get("obj ").unwrap().as_descriptor().unwrap()
  let items = nested.get("list").unwrap().as_items().unwrap()
  assert_eq(items.length(), 2)
  assert_eq(items[1].as_number(), Some(9.0))
  match map.get("missing") {
    None => ()
    Some(_) => abort("unexpected value")
  }
}

///|
test "descriptor/offset" {
  let w = @io.Writer::new()
  w.write_bytes(b"vscg")
  descriptor_body(w, 4L)
  let map = @descriptor.Descriptor::parse_at(w.to_bytes(), 4)
  let map = match map {
    Ok(v) => v
    Err(_) => abort("parse failed")
  }
  assert_eq(map.get("Text").unwrap().as_text(), Some("hello"))
}
