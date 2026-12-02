///|
/// `resource` 包中已知块的结构化解析测试。
///
/// 分辨率与版本信息的夹具都来自真实样本的实测布局，
/// 缩略图与 Alpha 名则按规范字段表构造（样本里没有足够小的可读案例）。

///|
/// 取某个资源块的摘要文案。
fn summary_of(id : Int32, payload : Bytes) -> String {
  let res = expect_resources(block(id, "", payload))
  res.items()[0].summary()
}

///|
/// `1layer.psd` 里 1005 块的 16 字节数据。
///
/// `0x00480000` = 72.0（16.16 定点），三个单位字段依次是 1 / 2 / 1 / 2。
let resolution_payload : Bytes = b"\x00\x48\x00\x00\x00\x01\x00\x02\x00\x48\x00\x00\x00\x01\x00\x02"

///|
test "parse_resolution_info" {
  match @resource.ResolutionInfo::parse(resolution_payload) {
    Ok(r) => {
      inspect(r.describe(), content="72 x 72 ppi")
      inspect(r.hres_unit, content="1")
      inspect(r.width_unit, content="2")
      inspect(r.vres_unit, content="1")
      inspect(r.height_unit, content="2")
      inspect("\{r}", content="72 x 72 ppi")
    }
    Err(e) => abort("unexpected error: \{e}")
  }
}

///|
/// 实测 `32bit.psd` 的水平分辨率原始值是 0x0047FFFF，即 71.99998474121094。
/// 直接打印会像坏数据，所以摘要保留两位小数。
test "resolution_rounds_to_two_decimals" {
  let w = @io.Writer::new()
  w.write_u32_be(0x0047FFFFL)
  w.write_u16_be(1)
  w.write_u16_be(2)
  w.write_u32_be(0x0047FFFFL)
  w.write_u16_be(1)
  w.write_u16_be(2)
  let payload = w.to_bytes()
  match @resource.ResolutionInfo::parse(payload) {
    Ok(r) => inspect(r.describe(), content="72 x 72 ppi")
    Err(e) => abort("unexpected error: \{e}")
  }
  inspect(summary_of(1005, payload), content="72 x 72 ppi")
}

///|
/// 每厘米单位。
test "resolution_per_centimeter" {
  let w = @io.Writer::new()
  w.write_u32_be(0x00B40000L) // 180.0
  w.write_u16_be(2)
  w.write_u16_be(2)
  w.write_u32_be(0x00B40000L)
  w.write_u16_be(2)
  w.write_u16_be(2)
  match @resource.ResolutionInfo::parse(w.to_bytes()) {
    Ok(r) => inspect(r.describe(), content="180 x 180 ppcm")
    Err(e) => abort("unexpected error: \{e}")
  }
}

///|
/// 数据不足时必须报错，而不是返回一个字段为零的「成功」结果。
test "resolution_rejects_short_payload" {
  match @resource.ResolutionInfo::parse(b"\x00\x48\x00\x00") {
    Ok(_) => abort("expected an error")
    Err(e) => {
      let msg = "\{e}"
      inspect(msg.contains("ResolutionInfo"), content="true")
      inspect(msg.contains("got 4"), content="true")
    }
  }
}

///|
/// 版本信息的夹具用写入端构造，并**校验总长为 93 字节**——
/// 这个数字来自实测 `1layer.psb`，能反向确认 UTF-16 串的长度语义正确
/// （若把码元数当字节数，总长会变成 139 或 185）。
fn version_info_payload() -> Bytes {
  let w = @io.Writer::new()
  w.write_u32_be_i32(1)
  w.write_u8(1)
  w.write_unicode_string("Adobe Photoshop")
  w.write_unicode_string("Adobe Photoshop CC 2017")
  w.write_u32_be_i32(1)
  w.to_bytes()
}

///|
test "parse_version_info" {
  let payload = version_info_payload()
  // 实测 1layer.psb 的 1057 块就是 93 字节
  inspect(payload.length(), content="93")
  match @resource.VersionInfo::parse(payload) {
    Ok(v) => {
      inspect(v.version, content="1")
      inspect(v.has_real_merged_data, content="true")
      inspect(v.writer_name, content="Adobe Photoshop")
      inspect(v.reader_name, content="Adobe Photoshop CC 2017")
      inspect(v.file_version, content="1")
      inspect(
        v.describe(),
        content="Adobe Photoshop -> Adobe Photoshop CC 2017 (v1)",
      )
    }
    Err(e) => abort("unexpected error: \{e}")
  }
}

///|
/// 非 BMP 字符（emoji）在 UTF-16 里占两个码元，长度字段必须是 2 而不是 1。
test "unicode_string_counts_utf16_units" {
  let w = @io.Writer::new()
  w.write_unicode_string("A")
  let one = w.to_bytes()
  inspect(one.length(), content="6") // 4 字节计数 + 2 字节内容
  let w2 = @io.Writer::new()
  w2.write_unicode_string("😀")
  let two = w2.to_bytes()
  inspect(two.length(), content="8") // 4 字节计数 + 4 字节内容（代理对）
  // 读回来必须是同一个字符
  let cur = @io.Reader::new(two)
  match cur.read_unicode_string() {
    Some(s) => inspect(s, content="😀")
    None => abort("unexpected error")
  }
}

///|
/// 缩略图：28 字节头 + 图像数据。
fn thumbnail_payload(format : Int32, image : Bytes) -> Bytes {
  let w = @io.Writer::new()
  w.write_u32_be_i32(format)
  w.write_u32_be_i32(101)
  w.write_u32_be_i32(55)
  w.write_u32_be_i32(303)
  w.write_u32_be_i32(16665)
  w.write_u32_be_i32(image.length())
  w.write_u16_be(24)
  w.write_u16_be(1)
  w.write_bytes(image)
  w.to_bytes()
}

///|
test "parse_jpeg_thumbnail" {
  let payload = thumbnail_payload(1, b"JFIF!")
  match @resource.ThumbnailResource::parse(payload) {
    Ok(t) => {
      inspect(t.is_jpeg(), content="true")
      inspect(t.width, content="101")
      inspect(t.height, content="55")
      inspect(t.bits_per_pixel, content="24")
      inspect(t.planes, content="1")
      inspect(t.total_size, content="16665")
      inspect(t.data.length(), content="5")
      inspect(t.data == b"JFIF!", content="true")
      inspect(t.describe(), content="101x55 JPEG, 5 byte(s)")
    }
    Err(e) => abort("unexpected error: \{e}")
  }
}

///|
/// 原始 RGB 缩略图（格式 0）。
test "parse_raw_thumbnail" {
  let payload = thumbnail_payload(0, b"\x01\x02\x03")
  match @resource.ThumbnailResource::parse(payload) {
    Ok(t) => {
      inspect(t.is_jpeg(), content="false")
      inspect(t.describe(), content="101x55 raw, 3 byte(s)")
    }
    Err(e) => abort("unexpected error: \{e}")
  }
}

///|
/// 缩略图头不足 28 字节。
test "thumbnail_rejects_short_header" {
  match @resource.ThumbnailResource::parse(b"\x00\x00\x00\x01") {
    Ok(_) => abort("expected an error")
    Err(e) =>
      inspect("\{e}".contains("Thumbnail needs at least 28"), content="true")
  }
}

///|
/// Alpha 通道名是一串 Pascal 字符串，没有计数前缀。
test "parse_alpha_channel_names" {
  let w = @io.Writer::new()
  w.write_pascal_string("Alpha 1")
  w.write_pascal_string("")
  let names_result = @resource.parse_alpha_channel_names(w.to_bytes())
  match names_result {
    Ok(names) => {
      inspect(names.length(), content="2")
      inspect(names[0], content="Alpha 1")
      inspect(names[1], content="")
    }
    Err(e) => abort("unexpected error: \{e}")
  }
  inspect(summary_of(1006, w.to_bytes()), content="Alpha 1, ")
}

///|
/// 空内容。
test "empty_alpha_channel_names" {
  match @resource.parse_alpha_channel_names(b"") {
    Ok(names) => inspect(names.length(), content="0")
    Err(e) => abort("unexpected error: \{e}")
  }
  inspect(summary_of(1006, b""), content="no names")
}

///|
/// 摘要按 ID 分派：不透明块只报字节数，不尝试解析。
test "summary_dispatch_opaque_kinds" {
  inspect(summary_of(1039, b"\x00\x01\x02"), content="3 byte(s) ICC profile")
  inspect(summary_of(1060, b"<x/>"), content="4 byte(s) XML")
  inspect(summary_of(1050, b"\x00\x00\x00\x00"), content="4 byte(s) slices")
  inspect(summary_of(4000, b"\xaa\xbb"), content="2 byte(s)")
}

///|
/// 已知 ID 但内容损坏时，摘要降级为字节数而不是整体失败——
/// `info` 命令的目标是让用户看到文件里有什么。
test "summary_degrades_on_corrupt_payload" {
  inspect(summary_of(1005, b"\x00\x01"), content="2 byte(s)")
  inspect(summary_of(1057, b"\x00\x01"), content="2 byte(s)")
  inspect(summary_of(1036, b"\x00\x01"), content="2 byte(s)")
}

///|
/// 完整链路：真实 42 字节分区 → 第一个块 1005 → 摘要。
test "summary_on_real_section" {
  let res = expect_resources(real_resources)
  inspect(res.items()[0].summary(), content="72 x 72 ppi")
  inspect(res.items()[1].summary(), content="2 byte(s)")
}
