///|
/// 校验与差分测试：最小合法文件 + 三类典型损坏 + 结构差分。

///|
fn minimal(width : Int32, image : Bytes) -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(
    @header.FileHeader::new(
      1,
      4,
      1,
      width,
      @spec.Depth::Bit8,
      @spec.ColorMode::Rgb,
    ).write(),
  )
  w.write_u32_be(0L)
  w.write_u32_be(0L)
  w.write_u32_be(0L)
  w.write_bytes(image)
  w.to_bytes()
}

///|
fn good_image() -> Bytes {
  b"\x00\x00\x00\x00\x00\x00"
}

///|
test "validate/clean_file" {
  let report = @validate.validate(minimal(1, good_image()))
  assert_false(report.has_errors())
  assert_eq(report.error_count(), 0)
  assert_eq(report.info_count(), 1)
  assert_true(report.to_text().contains("没有图层分区"))
  assert_true(report.to_json().contains("\"errors\":0"))
}

///|
test "validate/short_image_data" {
  let report = @validate.validate(minimal(1, b"\x00\x00\x00\x00\x00"))
  assert_true(report.has_errors())
  let text = report.to_text()
  assert_true(text.contains("image_data/length"))
}

///|
test "validate/bad_compression" {
  let report = @validate.validate(minimal(1, b"\x00\x09\x00\x00\x00\x00"))
  assert_true(report.to_text().contains("未知压缩方式 9"))
}

///|
test "validate/zero_dimensions" {
  let w = @io.Writer::new()
  w.write_bytes(
    @header.FileHeader::new(1, 4, 0, 0, @spec.Depth::Bit8, @spec.ColorMode::Rgb).write(),
  )
  w.write_u32_be(0L)
  w.write_u32_be(0L)
  w.write_u32_be(0L)
  let report = @validate.validate(w.to_bytes())
  assert_true(report.to_text().contains("画布尺寸必须为正"))
}

///|
test "validate/diff" {
  let left = minimal(1, good_image())
  let right = minimal(2, good_image())
  let diffs = @validate.diff_documents(left, right)
  let mut has_width = false
  for item in diffs {
    if item.field() == "header.width" {
      has_width = true
      assert_eq(item.left(), "1")
      assert_eq(item.right(), "2")
    }
  }
  assert_true(has_width)
  let markdown = @validate.diff_markdown("a.psd", "b.psd", diffs)
  assert_true(markdown.contains("| header.width | 1 | 2 |"))
  assert_true(markdown.contains("# PSD 差分报告"))
}
