///|
/// 描述符序列化测试：与解析器互为反方向。

///|
test "descriptor/write_roundtrip" {
  let d = @descriptor.Descriptor::new("null")
  d.put_text("Txt ", "hello")
  d.put_number("size", 12.5)
  d.put_integer("count", -3)
  d.put_bool("flag", true)
  let block = @descriptor.DescriptorBlock::parse(
    @descriptor.DescriptorBlock::to_bytes(16, d),
  ).unwrap()
  assert_eq(block.version(), 16)
  assert_eq(block.descriptor().class_id(), "null")
  assert_eq(block.descriptor().get("Txt ").unwrap().as_text(), Some("hello"))
  assert_eq(block.descriptor().get("size").unwrap().as_number(), Some(12.5))
  assert_eq(block.descriptor().get("count").unwrap().as_number(), Some(-3.0))
  assert_eq(block.descriptor().get("flag").unwrap().as_bool(), Some(true))
}

///|
test "descriptor/write_nested" {
  let inner = @descriptor.Descriptor::new("RGBC")
  inner.put_number("Rd  ", 1.0)
  inner.put_number("Grn ", 0.5)
  let outer = @descriptor.Descriptor::new("SoCo")
  outer.put_descriptor("Clr ", inner)
  outer.put_items("List", [
    @descriptor.DescriptorValue::Text("a"),
    @descriptor.DescriptorValue::Integer(2L),
  ])
  let parsed = @descriptor.Descriptor::parse_at(outer.to_bytes(), 0).unwrap()
  assert_eq(
    parsed.get("Clr ").unwrap().as_descriptor().unwrap().class_id(),
    "RGBC",
  )
  let items = parsed.get("List").unwrap().as_items().unwrap()
  assert_eq(items.length(), 2)
  assert_eq(items[0].as_text(), Some("a"))
  assert_eq(items[1].as_number(), Some(2.0))
}

///|
test "descriptor/write_raw" {
  let d = @descriptor.Descriptor::new("null")
  d.put_raw("data", b"\x01\x02\x03")
  let parsed = @descriptor.Descriptor::parse_at(d.to_bytes(), 0).unwrap()
  assert_eq(parsed.get("data").unwrap().as_raw(), Some(b"\x01\x02\x03"))
}

///|
test "descriptor/write_unicode" {
  let d = @descriptor.Descriptor::new("null")
  d.put_text("name", "月光")
  let parsed = @descriptor.Descriptor::parse_at(d.to_bytes(), 0).unwrap()
  assert_eq(parsed.get("name").unwrap().as_text(), Some("月光"))
}
