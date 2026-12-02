///|
/// 往返校验测试：自建文档、JSON 输出、损坏输入。

///|
fn sample_document() -> Bytes {
  let rgba = b"\xff\x00\x00\xff\x00\xff\x00\x80\x00\x00\xff\xff\xff\xff\xff\x00"
  let layer = @writer.LayerSpec::new("Layer 1", 0, 0, 2, 2)
  let _ = layer.set_rgba8(rgba)
  let stack = @writer.LayerStack::new()
  stack.add(layer)
  let header = @header.FileHeader::new(
    1,
    4,
    2,
    2,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  @writer.Document::new(
    header,
    b"",
    [],
    Some(stack.to_bytes(false)),
    @writer.raw_image_data(@writer.split_rgba8(rgba, 2, 2)),
  ).to_bytes()
}

///|
test "roundtrip/generated_document" {
  let report = @roundtrip.verify(sample_document()).unwrap()
  assert_true(report.is_ok())
  assert_true(report.header_equal())
  assert_true(report.resources_equal())
  assert_true(report.structure_equal())
  assert_true(report.pixels_equal())
  assert_eq(report.layer_count(), 1)
  assert_eq(report.channels_compared(), 4)
  assert_eq(report.mismatches().length(), 0)
}

///|
test "roundtrip/json" {
  let report = @roundtrip.verify(sample_document()).unwrap()
  let json = report.to_json()
  assert_true(json.contains("\"ok\":true"))
  assert_true(json.contains("\"channels\":4"))
}

///|
test "roundtrip/text" {
  let report = @roundtrip.verify(sample_document()).unwrap()
  let text = report.to_text()
  assert_true(text.contains("像素 一致"))
  assert_true(text.contains("图层记录 1 条"))
}

///|
test "roundtrip/bad_header" {
  let result = @roundtrip.verify(b"not a psd")
  assert_true(
    match result {
      Err(_) => true
      Ok(_) => false
    },
  )
}

///|
test "roundtrip/rewrite_bytes" {
  let original = sample_document()
  let rewritten = @roundtrip.rewrite(original).unwrap()
  let report = @roundtrip.verify(rewritten).unwrap()
  assert_true(report.is_ok())
  let header = @header.FileHeader::parse(rewritten).unwrap()
  assert_eq(header.width, 2)
  assert_eq(header.height, 2)
}

///|
test "roundtrip/empty_document" {
  let header = @header.FileHeader::new(
    1,
    3,
    1,
    1,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  let bytes = @writer.Document::new(
    header,
    b"",
    [],
    None,
    @writer.raw_image_data([b"\x00", b"\x00", b"\x00"]),
  ).to_bytes()
  let report = @roundtrip.verify(bytes).unwrap()
  assert_true(report.is_ok())
  assert_eq(report.layer_count(), 0)
}
