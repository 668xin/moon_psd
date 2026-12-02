///|
/// `header` 包单元测试。
///
/// 夹具全部取自真实样本的实测字节（`1layer.psd` / `1layer.psb`），
/// 不是按文档手搓的——手搓的字节容易同时把实现和期望值写错，
/// 然后测试通过但代码是错的。

///|
/// `1layer.psd` 的 26 字节文件头。
///
/// 拆解：`8BPS` | 版本 1 | 6 字节零 | 通道 3 | 高 0x37(55) | 宽 0x65(101) | 位深 8 | 模式 3
let hdr_psd : Bytes = b"\x38\x42\x50\x53\x00\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08\x00\x03"

///|
/// `1layer.psb` 的 26 字节文件头。与 PSD 版本唯一的差别是版本号 2。
let hdr_psb : Bytes = b"\x38\x42\x50\x53\x00\x02\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08\x00\x03"

///|
/// 解析成功时取出文件头；失败直接终止并打印原因，避免测试里层层嵌套 `match`。
fn expect_header(data : Bytes) -> @header.FileHeader {
  match @header.FileHeader::parse(data) {
    Ok(h) => h
    Err(e) => abort("unexpected parse error: \{e}")
  }
}

///|
/// 解析必须失败，并返回错误的可读文案。
fn expect_header_error(data : Bytes) -> String {
  match @header.FileHeader::parse(data) {
    Ok(_) => abort("expected an error, but parse succeeded")
    Err(e) => "\{e}"
  }
}

///|
test "parse_psd_header" {
  let h = expect_header(hdr_psd)
  inspect(h.version, content="1")
  inspect(h.channels, content="3")
  inspect(h.height, content="55")
  inspect(h.width, content="101")
  inspect(h.depth, content="Bit8")
  inspect(h.color_mode, content="Rgb")
  inspect(h.is_psb(), content="false")
  inspect(h.reserved.length(), content="6")
}

///|
/// 高在前、宽在后。写反了不会报错，只会让后续按行读通道整体错位，
/// 所以这里单独钉住这两个数值。
test "parse_psd_header_height_before_width" {
  let h = expect_header(hdr_psd)
  inspect(h.height, content="55")
  inspect(h.width, content="101")
  inspect(h.height == h.width, content="false")
}

///|
test "parse_psb_header" {
  let h = expect_header(hdr_psb)
  inspect(h.version, content="2")
  inspect(h.is_psb(), content="true")
  inspect(h.width, content="101")
  inspect(h.height, content="55")
}

///|
test "reject_bad_signature" {
  // 末位改成 X：8BPX
  let data : Bytes = b"\x38\x42\x50\x58\x00\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08\x00\x03"
  inspect(
    expect_header_error(data),
    content="bad signature: expected 8BPS, got 38425058",
  )
}

///|
/// 版本 3 必须被拒绝，而不是被当成 PSD 继续往下读。
test "reject_unsupported_version" {
  let data : Bytes = b"\x38\x42\x50\x53\x00\x03\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08\x00\x03"
  inspect(
    expect_header_error(data),
    content="unsupported version 3: expected 1 (PSD) or 2 (PSB)",
  )
}

///|
/// 版本 0 同样非法（有些损坏文件会把版本字段清空）。
test "reject_version_zero" {
  let data : Bytes = b"\x38\x42\x50\x53\x00\x00\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08\x00\x03"
  inspect(
    expect_header_error(data),
    content="unsupported version 0: expected 1 (PSD) or 2 (PSB)",
  )
}

///|
/// 位深 7 不存在。宽松映射会把它静默变成 8 位，这里要求报错。
test "reject_invalid_depth" {
  let data : Bytes = b"\x38\x42\x50\x53\x00\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x07\x00\x03"
  inspect(expect_header_error(data), content="invalid value for depth: 7")
}

///|
/// 色彩模式 5 是保留值，不是合法模式。
test "reject_invalid_color_mode" {
  let data : Bytes = b"\x38\x42\x50\x53\x00\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08\x00\x05"
  inspect(expect_header_error(data), content="invalid value for color mode: 5")
}

///|
/// 只有 24 字节（缺色彩模式字段）时必须报「数据不足」，并指出需要 2 字节。
test "reject_truncated_header" {
  let data : Bytes = b"\x38\x42\x50\x53\x00\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x37\x00\x00\x00\x65\x00\x08"
  inspect(
    expect_header_error(data),
    content="unexpected end of data at offset 24: need 2 byte(s), 0 available",
  )
}

///|
/// 空数据。
test "reject_empty_input" {
  let data : Bytes = b""
  inspect(
    expect_header_error(data),
    content="unexpected end of data at offset 0: need 4 byte(s), 0 available",
  )
}

///|
/// 解析后再写回，必须逐字节相等。这是「读懂了」的最强证据。
test "write_roundtrip_is_byte_identical" {
  let h = expect_header(hdr_psd)
  let out = h.write()
  inspect(out.length(), content="26")
  inspect(out == hdr_psd, content="true")
}

///|
/// PSB 版本同样要能逐字节写回（版本字段 2）。
test "write_roundtrip_psb" {
  let h = expect_header(hdr_psb)
  inspect(h.write() == hdr_psb, content="true")
}

///|
/// 新构造的头写出来后再解析，字段必须一致。
test "new_header_roundtrip" {
  let h = @header.FileHeader::new(
    1,
    4,
    300,
    400,
    @spec.Depth::Bit16,
    @spec.ColorMode::Cmyk,
  )
  let back = expect_header(h.write())
  inspect(back.channels, content="4")
  inspect(back.height, content="300")
  inspect(back.width, content="400")
  inspect(back.depth, content="Bit16")
  inspect(back.color_mode, content="Cmyk")
}

///|
/// 保留字段长度不是 6 时，写盘要补零/截断，而不是写出错位的文件。
test "write_normalizes_reserved_field" {
  let h = @header.FileHeader::new(
    1,
    3,
    55,
    101,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  let out = h.write()
  inspect(out.length(), content="26")
  inspect(out == hdr_psd, content="true")
}

///|
/// 像素总数用 Int64，避免大画布溢出。
test "pixel_count" {
  let h = expect_header(hdr_psd)
  inspect(h.pixel_count(), content="5555")
  let big = @header.FileHeader::new(
    2,
    3,
    300000,
    300000,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  inspect(big.pixel_count(), content="90000000000")
}

///|
/// 每样本字节数与每行字节数。1 位位图按位打包，按 8 像素 1 字节向上取整。
test "channel_geometry" {
  let d1 = @header.FileHeader::new(
    1,
    1,
    10,
    17,
    @spec.Depth::Bit1,
    @spec.ColorMode::Bitmap,
  )
  inspect(d1.bytes_per_sample(), content="1")
  // 17 像素 → 3 字节（16 像素 2 字节 + 1 像素 1 字节）
  inspect(d1.channel_bytes_per_row(), content="3")
  let d8 = @header.FileHeader::new(
    1,
    3,
    55,
    101,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
  inspect(d8.bytes_per_sample(), content="1")
  inspect(d8.channel_bytes_per_row(), content="101")
  let d16 = @header.FileHeader::new(
    1,
    3,
    5,
    5,
    @spec.Depth::Bit16,
    @spec.ColorMode::Rgb,
  )
  inspect(d16.bytes_per_sample(), content="2")
  inspect(d16.channel_bytes_per_row(), content="10")
  let d32 = @header.FileHeader::new(
    1,
    3,
    150,
    100,
    @spec.Depth::Bit32,
    @spec.ColorMode::Rgb,
  )
  inspect(d32.bytes_per_sample(), content="4")
  inspect(d32.channel_bytes_per_row(), content="400")
}

///|
/// Show 输出是一行摘要，CLI 直接打印。
test "header_shape" {
  let h = expect_header(hdr_psd)
  inspect("\{h}", content="PSD 101x55, 3 channel(s), Bit8 depth, Rgb mode")
  let p = expect_header(hdr_psb)
  inspect("\{p}", content="PSB 101x55, 3 channel(s), Bit8 depth, Rgb mode")
}
