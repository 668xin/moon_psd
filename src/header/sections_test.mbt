///|
/// `SectionLayout` 单元测试。
///
/// 分区偏移只能靠顺序累加得到，中间任何一个长度字段读错宽度，
/// 后面三个分区的偏移全错。所以这里对 PSD / PSB 分别钉住**每个偏移**。

///|
/// 按规范的顺序拼一个完整文件：
/// 文件头 → [长度 + 数据] × 3 → 图像数据（无长度字段）。
fn build_file(
  version : Int32,
  cm : Bytes,
  ir : Bytes,
  lm : Bytes,
  img : Bytes,
) -> Bytes {
  let w = @io.Writer::new()
  let h = @header.FileHeader::new(
    version,
    3,
    55,
    101,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  w.write_bytes(h.write())
  w.write_u32_be_i32(cm.length())
  w.write_bytes(cm)
  w.write_u32_be_i32(ir.length())
  w.write_bytes(ir)
  if version == 2 {
    w.write_u64_be(lm.length().to_int64())
  } else {
    w.write_u32_be_i32(lm.length())
  }
  w.write_bytes(lm)
  w.write_bytes(img)
  w.to_bytes()
}

///|
/// 解析成功时取出布局。
fn expect_layout(data : Bytes) -> @header.SectionLayout {
  match @header.SectionLayout::parse(data) {
    Ok(l) => l
    Err(e) => abort("unexpected layout error: \{e}")
  }
}

///|
/// 解析必须失败，返回错误文案。
fn expect_layout_error(data : Bytes) -> String {
  match @header.SectionLayout::parse(data) {
    Ok(_) => abort("expected an error, but layout parsed")
    Err(e) => "\{e}"
  }
}

///|
/// 42 字节的一份资源分区内容（取自 `1layer.psd`），仅用于把偏移算实。
fn tiny_resources() -> Bytes {
  b"\x38\x42\x49\x4d\x03\xed\x00\x00\x00\x00\x00\x10\x00\x48\x00\x00\x00\x01\x00\x01\x00\x48\x00\x00\x00\x01\x00\x01\x38\x42\x49\x4d\x04\x00\x00\x00\x00\x00\x00\x02\x00\x00"
}

///|
/// PSD：长度字段都是 4 字节。
/// 26 + 4 + 0 + 4 + 42 + 4 + 10 = 90，图像数据从 90 开始。
test "layout_psd_offsets" {
  let data = build_file(1, b"", tiny_resources(), b"0123456789", b"\x00\x00ab")
  let layout = expect_layout(data)
  inspect(layout.color_mode_data.offset, content="30")
  inspect(layout.color_mode_data.length, content="0")
  inspect(layout.image_resources.offset, content="34")
  inspect(layout.image_resources.length, content="42")
  inspect(layout.layer_and_mask.offset, content="80")
  inspect(layout.layer_and_mask.length, content="10")
  inspect(layout.image_data.offset, content="90")
  inspect(layout.image_data.length, content="4")
  inspect(layout.file_size, content="94")
}

///|
/// PSB：Layer and Mask 的长度字段变成 8 字节，后面所有偏移整体后移 4。
/// 这正是「把 PSB 当 PSD 读会得到长度 0」那个坑的正面验证。
test "layout_psb_offsets_shift_by_four" {
  let data = build_file(2, b"", tiny_resources(), b"0123456789", b"\x00\x00ab")
  let layout = expect_layout(data)
  inspect(layout.color_mode_data.offset, content="30")
  inspect(layout.image_resources.offset, content="34")
  inspect(layout.image_resources.length, content="42")
  inspect(layout.layer_and_mask.offset, content="84")
  inspect(layout.layer_and_mask.length, content="10")
  inspect(layout.image_data.offset, content="94")
  inspect(layout.image_data.length, content="4")
  inspect(layout.file_size, content="98")
}

///|
/// Image Data 没有长度字段，必须一路延伸到文件末尾。
test "image_data_runs_to_eof" {
  let img : Bytes = b"\x00\x01\x02\x03\x04\x05\x07\x08\x09\x0a\x0b\x0c\x0d"
  let data = build_file(1, b"", b"", b"", img)
  let layout = expect_layout(data)
  inspect(layout.image_data.length, content="13")
  inspect(layout.image_data.end(), content="51")
  inspect(layout.is_consistent(), content="true")
  inspect(layout.declared_prefix_size(), content="38")
}

///|
/// 空分区（三个长度都是 0）。多数 RGB 文件就是这种形态。
test "all_sections_empty" {
  let data = build_file(1, b"", b"", b"", b"")
  let layout = expect_layout(data)
  inspect(layout.color_mode_data.is_empty(), content="true")
  inspect(layout.image_resources.is_empty(), content="true")
  inspect(layout.layer_and_mask.is_empty(), content="true")
  inspect(layout.image_data.is_empty(), content="true")
  inspect(layout.file_size, content="38")
}

///|
/// 分区声明的长度超过剩余数据时必须报错，并给出声明值与可用值。
test "reject_truncated_color_mode_section" {
  let w = @io.Writer::new()
  let h = @header.FileHeader::new(
    1,
    3,
    55,
    101,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  w.write_bytes(h.write())
  w.write_u32_be_i32(100) // 声明 100 字节
  w.write_bytes(b"\x01\x02") // 只给 2 字节
  let msg = expect_layout_error(w.to_bytes())
  inspect(msg.contains("Color Mode Data"), content="true")
  inspect(msg.contains("declares 100 byte(s)"), content="true")
  inspect(msg.contains("only 2 remain"), content="true")
}

///|
/// 文件头本身就不完整时，错误应来自文件头而不是分区。
test "reject_header_only_file" {
  let w = @io.Writer::new()
  let h = @header.FileHeader::new(
    1,
    3,
    55,
    101,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  w.write_bytes(h.write())
  let msg = expect_layout_error(w.to_bytes())
  inspect(msg.contains("unexpected end of data at offset 26"), content="true")
}

///|
/// 分区长度字段被篡改成接近 Int64 上限时，不能用 `offset + len` 判断
/// （会溢出成负数而误判为没超）。这里验证仍然报错。
test "reject_absurd_section_length" {
  let w = @io.Writer::new()
  let h = @header.FileHeader::new(
    2,
    3,
    55,
    101,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  w.write_bytes(h.write())
  w.write_u32_be_i32(0)
  w.write_u32_be_i32(0)
  w.write_u64_be(-1L) // 0xFFFFFFFFFFFFFFFF
  let msg = expect_layout_error(w.to_bytes())
  inspect(msg.contains("Layer and Mask Information"), content="true")
}

///|
/// `Span::slice` 按区间取字节，越界时截断而不是失败。
test "span_slice" {
  let data : Bytes = b"0123456789"
  let span = @header.Span::new(2L, 3L)
  inspect(span.slice(data) == b"234", content="true")
  let beyond = @header.Span::new(8L, 10L)
  inspect(beyond.slice(data).length(), content="2")
  let outside = @header.Span::new(100L, 5L)
  inspect(outside.slice(data).length(), content="0")
}

///|
/// Show 输出 `[offset, end)`。
test "span_shape" {
  let span = @header.Span::new(26L, 4L)
  inspect("\{span}", content="[26, 30)")
}
