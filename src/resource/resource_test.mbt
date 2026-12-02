///|
/// `resource` 包单元测试。
///
/// 头号夹具是 `1layer.psd` 的 42 字节资源分区实测字节——
/// 两个块、名字都是空、数据长度 16 与 2。这是最简单但最真实的一组，
/// 足以钉住 Pascal 空名的 `00 00` 两字节对齐这个坑。

///|
/// `1layer.psd` 的 Image Resources 分区内容（42 字节）。
///
/// 拆解：
/// `8BIM` + ID 1005 + 空名(2) + 长度 16 + 16 字节分辨率数据
/// `8BIM` + ID 1024 + 空名(2) + 长度 2 + `00 00`
let real_resources : Bytes = b"\x38\x42\x49\x4d\x03\xed\x00\x00\x00\x00\x00\x10\x00\x48\x00\x00\x00\x01\x00\x01\x00\x48\x00\x00\x00\x01\x00\x01\x38\x42\x49\x4d\x04\x00\x00\x00\x00\x00\x00\x02\x00\x00"

///|
/// 造一个资源块，块数据之后补齐到偶数（与真实文件一致）。
fn block(id : Int32, name : String, data : Bytes) -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(b"8BIM")
  w.write_u16_be(id)
  w.write_pascal_string(name)
  w.write_u32_be_i32(data.length())
  w.write_bytes(data)
  if w.length() % 2 == 1 {
    w.write_u8(0)
  }
  w.to_bytes()
}

///|
/// 拼接多个块。
fn concat(parts : Array[Bytes]) -> Bytes {
  let w = @io.Writer::new()
  for p in parts {
    w.write_bytes(p)
  }
  w.to_bytes()
}

///|
/// 解析成功时取出结果。
fn expect_resources(data : Bytes) -> @resource.ImageResources {
  match @resource.ImageResources::parse(data) {
    Ok(r) => r
    Err(e) => abort("unexpected resource error: \{e}")
  }
}

///|
/// 解析必须失败，返回错误文案。
fn expect_resource_error(data : Bytes) -> String {
  match @resource.ImageResources::parse(data) {
    Ok(_) => abort("expected an error, but parse succeeded")
    Err(e) => "\{e}"
  }
}

///|
test "parse_real_section" {
  let res = expect_resources(real_resources)
  inspect(res.count(), content="2")
  inspect(res.is_fully_consumed(), content="true")
  let items = res.items()
  inspect(items[0].id, content="1005")
  inspect(items[0].size(), content="16")
  inspect(items[0].name, content="")
  inspect(items[1].id, content="1024")
  inspect(items[1].size(), content="2")
}

///|
/// 全部块的签名必须是 8BIM。
test "signatures" {
  let res = expect_resources(real_resources)
  for item in res.items() {
    inspect(item.signature == b"8BIM", content="true")
  }
}

///|
/// 块数据长度为奇数时，后面必须跳过 1 字节填充，否则下一个块整体错位。
/// 这是三处易错点里最隐蔽的一处：简单样本的数据长度往往都是偶数。
test "odd_length_block_padding" {
  let data = concat([
    block(1005, "", b"\x01\x02\x03"), // 3 字节，奇数
    block(1024, "", b"\x04\x05"), // 2 字节
    block(1006, "", b"\x06"), // 1 字节，奇数
  ])
  let res = expect_resources(data)
  inspect(res.count(), content="3")
  inspect(res.is_fully_consumed(), content="true")
  let items = res.items()
  inspect(items[0].id, content="1005")
  inspect(items[0].size(), content="3")
  inspect(items[1].id, content="1024")
  inspect(items[1].size(), content="2")
  inspect(items[2].id, content="1006")
  inspect(items[2].size(), content="1")
}

///|
/// 非空名字：长度字节 + 内容 + 偶对齐。
test "named_block" {
  let data = block(1005, "abc", b"\x00\x01")
  let res = expect_resources(data)
  inspect(res.count(), content="1")
  inspect(res.items()[0].name, content="abc")
}

///|
/// 名字长度为奇数时（`1 + len` 为偶数，无需填充）。
test "name_padding_even" {
  let data = block(1005, "ab", b"\x00\x01")
  let res = expect_resources(data)
  inspect(res.items()[0].name, content="ab")
  inspect(res.is_fully_consumed(), content="true")
}

///|
/// 空分区。
test "empty_section" {
  let res = expect_resources(b"")
  inspect(res.count(), content="0")
  inspect(res.is_fully_consumed(), content="true")
}

///|
/// 签名不对时报错，并给出偏移与读到的字节。
test "reject_bad_signature" {
  let bad = concat([b"XTRM", b"\x03\xed\x00\x00\x00\x00\x00\x10", b"\x00"])
  let msg = expect_resource_error(bad)
  inspect(
    msg.contains("bad image resource signature at offset 0"),
    content="true",
  )
  inspect(msg.contains("got 5854524d"), content="true")
}

///|
/// 块数据声明长度超过剩余字节时报错。
test "reject_truncated_block" {
  let w = @io.Writer::new()
  w.write_bytes(b"8BIM")
  w.write_u16_be(1005)
  w.write_pascal_string("")
  w.write_u32_be_i32(100) // 声明 100 字节
  // 一个字节都不给
  let msg = expect_resource_error(w.to_bytes())
  inspect(msg.contains("need 100 byte(s)"), content="true")
  inspect(msg.contains("0 available"), content="true")
}

///|
/// 末尾不足 12 字节的残余不进解析，但要报告出来。
test "trailing_bytes_are_reported" {
  let data = concat([real_resources, b"\x01\x02\x03"])
  let res = expect_resources(data)
  inspect(res.count(), content="2")
  inspect(res.is_fully_consumed(), content="false")
  inspect(res.trailing().length(), content="3")
}

///|
/// 按 ID 查找。同 ID 多次出现时 `find` 取第一个，`all_of` 取全部。
test "lookup_by_id" {
  let data = concat([
    block(1005, "", b"\x00\x01"),
    block(1024, "", b"\x00\x02"),
    block(1005, "", b"\x00\x03"),
  ])
  let res = expect_resources(data)
  inspect(res.has(1005), content="true")
  inspect(res.has(1039), content="false")
  match res.find(1005) {
    None => abort("expected to find 1005")
    Some(item) => inspect(item.size(), content="2")
  }
  inspect(res.all_of(1005).length(), content="2")
  inspect(res.all_of(1039).length(), content="0")
  inspect(res.ids().length(), content="3")
  inspect(res.ids()[2], content="1005")
}

///|
/// 资源 ID → 类别 的分派。
test "resource_kind_dispatch" {
  inspect(@resource.ResourceKind::from_id(1005), content="ResolutionInfo")
  inspect(@resource.ResourceKind::from_id(1006), content="AlphaChannelNames")
  inspect(@resource.ResourceKind::from_id(1033), content="ThumbnailLegacy")
  inspect(@resource.ResourceKind::from_id(1036), content="Thumbnail")
  inspect(@resource.ResourceKind::from_id(1039), content="IccProfile")
  inspect(@resource.ResourceKind::from_id(1050), content="Slices")
  inspect(@resource.ResourceKind::from_id(1057), content="VersionInfo")
  inspect(@resource.ResourceKind::from_id(1060), content="XmpMetadata")
  // 厂商私有 ID 与未知 ID 都归 Unknown，但字节要保留
  inspect(@resource.ResourceKind::from_id(4000), content="Unknown")
  inspect(@resource.ResourceKind::from_id(10000), content="Unknown")
  inspect(@resource.ResourceKind::from_id(1024), content="Unknown")
}

///|
/// 类别回到 ID；Unknown 没有对应 ID。
test "resource_kind_id_roundtrip" {
  for id in [1005, 1006, 1033, 1036, 1039, 1050, 1057, 1060] {
    inspect(@resource.ResourceKind::from_id(id).id(), content=id.to_string())
  }
  inspect(@resource.ResourceKind::from_id(9999).id(), content="-1")
}

///|
/// 未知 ID 的数据必须逐字节保留——写盘往返依赖这一点。
test "unknown_block_is_preserved_verbatim" {
  let payload : Bytes = b"\xde\xad\xbe\xef"
  let res = expect_resources(block(4000, "", payload))
  match res.find(4000) {
    None => abort("expected to preserve block 4000")
    Some(item) => {
      inspect(item.data == payload, content="true")
      inspect(item.kind(), content="Unknown")
    }
  }
}

///|
/// Show 输出：`ID 类别 名称 N byte(s)`。
test "resource_shape" {
  let res = expect_resources(real_resources)
  inspect(
    "\{res.items()[0]}",
    content="1005 ResolutionInfo (unnamed) 16 byte(s)",
  )
}

///|
/// 带绝对偏移基准时，错误里的偏移要指向文件内真实位置。
test "error_offset_uses_base" {
  let bad = concat([b"XTRM", b"\x03\xed\x00\x00\x00\x00\x00\x10", b"\x00"])
  match @resource.ImageResources::parse_at(bad, 34L) {
    Ok(_) => abort("expected an error")
    Err(e) => inspect("\{e}".contains("at offset 34"), content="true")
  }
}
