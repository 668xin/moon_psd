///|
/// 附加信息块解析测试。
///
/// 重点钉住三件事：数据按 4 字节对齐、PSB 下只有特定 tag 的长度字段变 8 字节、
/// 未知 tag 原样透传。

///|
/// 解析 PSD 的块组。
fn parse_tags(data : Bytes) -> @layer.TaggedBlocks {
  match @layer.TaggedBlocks::parse(data, false, 0L) {
    Ok(v) => v
    Err(e) => abort("unexpected tagged block error: \{e}")
  }
}

///|
/// 解析 PSB 的块组。
fn parse_tags_psb(data : Bytes) -> @layer.TaggedBlocks {
  match @layer.TaggedBlocks::parse(data, true, 0L) {
    Ok(v) => v
    Err(e) => abort("unexpected tagged block error: \{e}")
  }
}

///|
/// 两个块：第一个数据长度 3（需要补齐 1 字节），第二个必须仍能正确解析。
test "tagged_block_padding_4" {
  let data = concat([
    tagged_data("abcd", b"\x01\x02\x03", false),
    tagged_data("lyid", u32_bytes(9), false),
  ])
  let blocks = parse_tags(data)
  inspect(blocks.count(), content="2")
  inspect(blocks.items()[0].key(), content="abcd")
  inspect(blocks.items()[0].size(), content="3")
  inspect(blocks.items()[1].key(), content="lyid")
  inspect(blocks.items()[1].as_u32() == Some(9), content="true")
  inspect(blocks.is_fully_consumed(), content="true")
}

///|
/// PSB 下 `Lr16` 的长度字段是 8 字节；`luni` 仍是 4 字节。
test "psb_long_tag_length" {
  let data = concat([
    tagged_data("Lr16", b"\x01\x02\x03\x04\x05", true),
    tagged_data("luni", unicode_bytes("Name"), true),
  ])
  let blocks = parse_tags_psb(data)
  inspect(blocks.count(), content="2")
  inspect(blocks.items()[0].key(), content="Lr16")
  inspect(blocks.items()[0].size(), content="5")
  inspect(blocks.items()[1].key(), content="luni")
  inspect(blocks.items()[1].as_unicode_string() == Some("Name"), content="true")
}

///|
/// 签名不是 8BIM / 8B64 时停止解析并保留 trailing，不拖垮整份文件。
test "bad_tag_signature_is_trailing" {
  let w = @io.Writer::new()
  w.write_bytes(b"XXXX")
  w.write_bytes(b"luni")
  w.write_u32_be_i32(0)
  let blocks = match @layer.TaggedBlocks::parse(w.to_bytes(), false, 0L) {
    Ok(v) => v
    Err(_) => abort("unexpected error")
  }
  inspect(blocks.count(), content="0")
  inspect(blocks.trailing().length(), content="12")
}

///|
/// 部分第三方写盘工具不给块数据补齐，下一块紧接数据开始。
test "unpadded_block_is_accepted" {
  let raw = @io.Writer::new()
  raw.write_bytes(b"8BIM")
  raw.write_bytes(b"abcd")
  raw.write_u32_be_i32(3)
  raw.write_bytes(b"\x01\x02\x03")
  let data = concat([raw.to_bytes(), tagged_data("lyid", u32_bytes(5), false)])
  let blocks = parse_tags(data)
  inspect(blocks.count(), content="2")
  inspect(blocks.items()[0].key(), content="abcd")
  inspect(blocks.items()[1].key(), content="lyid")
}

///|
/// 块组末尾的零填充不是残余数据。
test "zero_trailing_is_padding" {
  let data = concat([
    tagged_data("lyid", u32_bytes(1), false),
    b"\x00\x00\x00\x00",
  ])
  let blocks = parse_tags(data)
  inspect(blocks.count(), content="1")
  inspect(blocks.is_fully_consumed(), content="true")
}

///|
/// 不足一个最小块的尾部字节保留为 trailing，供上层诊断。
test "short_trailing_is_kept" {
  let data = concat([tagged_data("lyid", u32_bytes(1), false), b"\x00\x01"])
  let blocks = parse_tags(data)
  inspect(blocks.count(), content="1")
  inspect(blocks.trailing().length(), content="2")
  inspect(blocks.is_fully_consumed(), content="false")
}

///|
/// 1 字节 tag 的读取。
test "tag_as_byte" {
  let blocks = parse_tags(tagged_data("clbl", b"\x01", false))
  inspect(blocks.items()[0].as_byte() == Some(1), content="true")
}

///|
/// `lsct` 的取值 0–3 有效，其他值按普通图层处理。
test "section_divider_validation" {
  let valid = parse_tags(tagged_data("lsct", u32_bytes(2), false))
  inspect(valid.items()[0].section_divider() == Some(2), content="true")
  let invalid = parse_tags(tagged_data("lsct", u32_bytes(9), false))
  inspect(invalid.items()[0].section_divider() == None, content="true")
}

///|
/// 未知 tag 的摘要只报字节数，不尝试猜测语义。
test "unknown_tag_describe" {
  let blocks = parse_tags(tagged_data("zzzz", b"\x00\x00\x00", false))
  inspect(blocks.items()[0].describe(), content="zzzz (3 byte(s))")
}
