///|
/// `layer` 包单元测试。
///
/// 夹具全部是**手工拼出的字节**，而不是从真实文件截取：图层的每一项
///（有符号矩形、2 字节图层计数、4/8 字节通道长度、4 字节对齐的名字、
/// 附加信息块）都要能被单独钉住。真实样本回归在 S2 之后的语料测试里做。

///|
/// 拼接多段字节。
fn concat(parts : Array[Bytes]) -> Bytes {
  let w = @io.Writer::new()
  for p in parts {
    w.write_bytes(p)
  }
  w.to_bytes()
}

///|
/// 4 字节大端整数。
fn u32_bytes(v : Int32) -> Bytes {
  let w = @io.Writer::new()
  w.write_u32_be_i32(v)
  w.to_bytes()
}

///|
/// Unicode 字符串（`luni` 的形态）。
fn unicode_bytes(s : String) -> Bytes {
  let w = @io.Writer::new()
  w.write_unicode_string(s)
  w.to_bytes()
}

///|
/// 一个附加信息块，数据补齐到 4 字节。
fn tagged_data(key : String, data : Bytes, is_psb : Bool) -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(b"8BIM")
  w.write_bytes(@io.string_to_latin1(key))
  let width = @spec.tagged_block_length_width(key, is_psb)
  if width == 8 {
    w.write_u64_be(data.length().to_int64())
  } else {
    w.write_u32_be_i32(data.length())
  }
  w.write_bytes(data)
  let pad = (4 - data.length() % 4) % 4
  for _ in 0..<pad {
    w.write_u8(0)
  }
  w.to_bytes()
}

///|
/// 旧式图层名：1 字节长度 + Latin-1，补齐到 4 字节。
fn pascal4(name : String) -> Bytes {
  let w = @io.Writer::new()
  let body = @io.string_to_latin1(name)
  w.write_u8(body.length())
  w.write_bytes(body)
  let pad = (4 - (1 + body.length()) % 4) % 4
  for _ in 0..<pad {
    w.write_u8(0)
  }
  w.to_bytes()
}

///|
/// 拼一条完整的图层记录。
fn record_with(
  name : String,
  flags : Int32,
  channel_specs : Array[(Int32, Int64)],
  mask : Bytes,
  ranges : Bytes,
  tags : Array[Bytes],
  opacity : Int32,
  clipping : Int32,
  blend : String,
  blend_sig : Bytes,
  is_psb : Bool,
) -> Bytes {
  let extra = @io.Writer::new()
  extra.write_u32_be_i32(mask.length())
  extra.write_bytes(mask)
  extra.write_u32_be_i32(ranges.length())
  extra.write_bytes(ranges)
  extra.write_bytes(pascal4(name))
  for tag in tags {
    extra.write_bytes(tag)
  }
  let extra_bytes = extra.to_bytes()
  let w = @io.Writer::new()
  // 矩形：top / left / bottom / right
  w.write_u32_be_i32(0)
  w.write_u32_be_i32(0)
  w.write_u32_be_i32(55)
  w.write_u32_be_i32(101)
  w.write_u16_be(channel_specs.length())
  for spec in channel_specs {
    let (id, len) = spec
    w.write_i16_be(id)
    if is_psb {
      w.write_u64_be(len)
    } else {
      w.write_u32_be_i32(len.to_int())
    }
  }
  w.write_bytes(blend_sig)
  w.write_bytes(@io.string_to_latin1(blend))
  w.write_u8(opacity)
  w.write_u8(clipping)
  w.write_u8(flags)
  w.write_u8(0)
  w.write_u32_be_i32(extra_bytes.length())
  w.write_bytes(extra_bytes)
  w.to_bytes()
}

///|
/// 最简记录：N 个彩色通道、无蒙版、无附加信息块。
fn simple_record(name : String, flags : Int32, channel_count : Int32) -> Bytes {
  let specs : Array[(Int32, Int64)] = []
  for i in 0..<channel_count {
    specs.push((i, 0L))
  }
  record_with(name, flags, specs, b"", b"", [], 255, 0, "norm", b"8BIM", false)
}

///|
/// 带 `lsct` 的组标记记录。
fn group_record(name : String, kind : Int32) -> Bytes {
  record_with(
    name,
    0,
    [(0, 0L)],
    b"",
    b"",
    [tagged_data("lsct", u32_bytes(kind), false)],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
}

///|
/// Layer Info 主体（不含外层长度字段）。
fn layer_info_body(
  records : Array[Bytes],
  raw_count : Int32,
  channel_data : Bytes,
) -> Bytes {
  let w = @io.Writer::new()
  w.write_i16_be(raw_count)
  for record in records {
    w.write_bytes(record)
  }
  w.write_bytes(channel_data)
  w.to_bytes()
}

///|
/// 带长度字段的 Layer Info 分区。
fn layer_info(
  records : Array[Bytes],
  raw_count : Int32,
  channel_data : Bytes,
  is_psb : Bool,
) -> Bytes {
  let body = layer_info_body(records, raw_count, channel_data)
  let w = @io.Writer::new()
  if is_psb {
    w.write_u64_be(body.length().to_int64())
  } else {
    w.write_u32_be_i32(body.length())
  }
  w.write_bytes(body)
  w.to_bytes()
}

///|
/// 解析 PSD 的 Layer Info。
fn parse_info(data : Bytes) -> @layer.LayerInfo {
  match @layer.LayerInfo::parse(data, false, 0L) {
    Ok(v) => v
    Err(e) => abort("unexpected layer info error: \{e}")
  }
}

///|
/// 解析 PSB 的 Layer Info。
fn parse_info_psb(data : Bytes) -> @layer.LayerInfo {
  match @layer.LayerInfo::parse(data, true, 0L) {
    Ok(v) => v
    Err(e) => abort("unexpected layer info error: \{e}")
  }
}

///|
/// 解析必须失败，返回错误文案。
fn expect_info_error(data : Bytes) -> String {
  match @layer.LayerInfo::parse(data, false, 0L) {
    Ok(_) => abort("expected an error, but parse succeeded")
    Err(e) => "\{e}"
  }
}

///|
/// 解析单个图层并断言基本字段。
test "parse_single_layer" {
  let tags : Array[Bytes] = [
    tagged_data("luni", unicode_bytes("图层一"), false),
    tagged_data("lyid", u32_bytes(7), false),
  ]
  let record = record_with(
    "Layer 1",
    0,
    [(0, 0L), (1, 0L), (2, 0L)],
    b"",
    b"",
    tags,
    200,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([record], 1, b"", false))
  inspect(info.count(), content="1")
  inspect(info.layers()[0].rect().width(), content="101")
  inspect(info.layers()[0].rect().height(), content="55")
  inspect(info.layers()[0].channel_count(), content="3")
  inspect(info.layers()[0].blend_key(), content="norm")
  inspect(info.layers()[0].opacity(), content="200")
  inspect(info.layers()[0].name(), content="Layer 1")
  inspect(info.layers()[0].display_name(), content="图层一")
  inspect(info.layers()[0].layer_id() == Some(7), content="true")
}

///|
/// 图层矩形可以为负：不能被当成无符号读成 40 多亿。
test "negative_rect_coordinates" {
  let extra = @io.Writer::new()
  extra.write_u32_be_i32(0)
  extra.write_u32_be_i32(0)
  extra.write_bytes(pascal4("Neg"))
  let extra_bytes = extra.to_bytes()
  let w = @io.Writer::new()
  w.write_u32_be_i32(-10)
  w.write_u32_be_i32(-20)
  w.write_u32_be_i32(30)
  w.write_u32_be_i32(40)
  w.write_u16_be(0)
  w.write_bytes(b"8BIM")
  w.write_bytes(b"norm")
  w.write_u8(255)
  w.write_u8(0)
  w.write_u8(0)
  w.write_u8(0)
  w.write_u32_be_i32(extra_bytes.length())
  w.write_bytes(extra_bytes)
  let info = parse_info(layer_info([w.to_bytes()], 1, b"", false))
  let rect = info.layers()[0].rect()
  inspect(rect.top(), content="-10")
  inspect(rect.left(), content="-20")
  inspect(rect.width(), content="60")
  inspect(rect.height(), content="40")
}

///|
/// 图层计数为负：首通道携带合并透明度，取绝对值才是层数。
test "parse_negative_layer_count" {
  let record = simple_record("Only", 0, 3)
  let info = parse_info(layer_info([record], -1, b"", false))
  inspect(info.count(), content="1")
  inspect(info.raw_layer_count(), content="-1")
  inspect(info.has_transparency_merged(), content="true")
}

///|
/// 标志位：bit 1 是隐藏，bit 0 是保护透明，bit 4 是像素无关。
test "layer_flags" {
  let hidden = parse_info(
    layer_info([simple_record("Hidden", 0x02, 3)], 1, b"", false),
  )
  inspect(hidden.layers()[0].is_visible(), content="false")
  let guarded = parse_info(
    layer_info([simple_record("Protected", 0x11, 3)], 1, b"", false),
  )
  inspect(guarded.layers()[0].is_visible(), content="true")
  inspect(guarded.layers()[0].is_transparency_protected(), content="true")
  inspect(guarded.layers()[0].is_pixel_data_irrelevant(), content="true")
}

///|
/// 剪贴标志与不透明度。
test "clipping_and_opacity" {
  let record = record_with(
    "Clipped",
    0,
    [(0, 0L)],
    b"",
    b"",
    [],
    128,
    1,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([record], 1, b"", false))
  inspect(info.layers()[0].is_clipping(), content="true")
  inspect(info.layers()[0].clipping(), content="1")
  inspect(info.layers()[0].opacity(), content="128")
}

///|
/// 蒙版与混合范围原始字节必须原样保留（S4 再解析内部结构）。
test "preserve_mask_and_ranges" {
  let record = record_with(
    "Masked",
    0,
    [(0, 0L)],
    b"\x01\x02\x03",
    b"\x04\x05",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([record], 1, b"", false))
  inspect(info.layers()[0].mask_data() == b"\x01\x02\x03", content="true")
  inspect(info.layers()[0].blending_ranges() == b"\x04\x05", content="true")
  inspect(info.layers()[0].has_mask(), content="true")
}

///|
/// PSB 的通道长度是 8 字节，不能按 4 字节读。
test "parse_psb_channel_length" {
  let record = record_with(
    "Big",
    0,
    [(0, 3L), (1, 0L)],
    b"",
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    true,
  )
  let info = parse_info_psb(layer_info([record], 1, b"\x00\x01\x02", true))
  inspect(info.count(), content="1")
  inspect(info.layers()[0].channels()[0].data_length(), content="3")
  inspect(info.layers()[0].channels()[1].data_length(), content="0")
}

///|
/// 通道数据偏移按记录顺序累加，供 S3 解码时切片。
test "channel_data_offsets" {
  let record = record_with(
    "Offsets",
    0,
    [(0, 2L), (1, 3L)],
    b"",
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let channel_data = b"\x0A\x0B\x0C\x0D\x0E"
  let info = parse_info(layer_info([record], 1, channel_data, false))
  let channels = info.layers()[0].channels()
  inspect(
    info.channel_data_start() == (2 + record.length()).to_int64(),
    content="true",
  )
  inspect(
    channels[0].data_offset() == (2 + record.length()).to_int64(),
    content="true",
  )
  inspect(
    channels[1].data_offset() == (4 + record.length()).to_int64(),
    content="true",
  )
}

///|
/// 按通道信息表切出通道原始字节，供 S3 的通道解码直接使用。
test "channel_data_accessor" {
  let record = record_with(
    "Pixels",
    0,
    [(0, 5L)],
    b"",
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let payload = b"\x00\x00\x01\x02\x03"
  let info = parse_info(layer_info([record], 1, payload, false))
  let channel = info.layers()[0].channels()[0]
  inspect(info.channel_data(channel) == Some(payload), content="true")
  // 越界长度不抛错，返回 None。
  let bogus = @layer.LayerChannel::new(0, 99L)
  inspect(info.channel_data(bogus) == None, content="true")
}

///|
/// 混合模式签名必须是 8BIM / 8B64。
test "reject_bad_blend_signature" {
  let record = record_with(
    "Bad",
    0,
    [(0, 0L)],
    b"",
    b"",
    [],
    255,
    0,
    "norm",
    b"XXXX",
    false,
  )
  let error = expect_info_error(layer_info([record], 1, b"", false))
  inspect(error.length() > 0, content="true")
}

///|
/// 通道声明长度超过剩余数据时必须报错，不能读到别的字段。
test "reject_truncated_channel_data" {
  let record = record_with(
    "Truncated",
    0,
    [(0, 5L)],
    b"",
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let error = expect_info_error(layer_info([record], 1, b"", false))
  inspect(error.length() > 0, content="true")
}

///|
/// 附加数据长度超出实际字节时必须报错。
test "reject_truncated_extra_data" {
  let record = simple_record("Cut", 0, 1)
  let cut = record[0:record.length() - 2].to_owned()
  let error = expect_info_error(layer_info([cut], 1, b"", false))
  inspect(error.length() > 0, content="true")
}

///|
/// 未知附加信息块必须原样保留。
test "unknown_tag_is_preserved" {
  let record = record_with(
    "Unknown",
    0,
    [(0, 0L)],
    b"",
    b"",
    [tagged_data("abcd", b"\x01\x02\x03", false)],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([record], 1, b"", false))
  let block = info.layers()[0].tagged_blocks()[0]
  inspect(block.key(), content="abcd")
  inspect(block.data() == b"\x01\x02\x03", content="true")
}

///|
/// `lsct` 与 `lyid` 的结构化读取。
test "section_divider_and_layer_id" {
  let record = record_with(
    "Group",
    0,
    [(0, 0L)],
    b"",
    b"",
    [
      tagged_data("lsct", u32_bytes(2), false),
      tagged_data("lyid", u32_bytes(42), false),
    ],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([record], 1, b"", false))
  inspect(info.layers()[0].section_divider() == Some(2), content="true")
  inspect(info.layers()[0].is_group_marker(), content="true")
  inspect(info.layers()[0].layer_id() == Some(42), content="true")
}

///|
/// 零长度的 Layer Info 表示没有图层。
test "empty_layer_info" {
  let info = parse_info(u32_bytes(0))
  inspect(info.count(), content="0")
  inspect(info.has_transparency_merged(), content="false")
}
