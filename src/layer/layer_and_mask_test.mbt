///|
/// Layer and Mask 分区级解析测试。
///
/// 这里覆盖两个最容易误判的边界：
/// 1. 全局图层蒙版可能被整个省略，此时附加信息块紧跟在 Layer Info 之后；
/// 2. 16/32 位文档可能把图层数据放进 `Lr16` / `Lr32`，主 Layer Info 为空。

///|
/// 8 字节大端整数。
fn u64_bytes(v : Int64) -> Bytes {
  let w = @io.Writer::new()
  w.write_u64_be(v)
  w.to_bytes()
}

///|
/// 拼接分区内容：Layer Info + 可选全局蒙版 + 附加信息块。
fn lam_bytes(
  layer_info_bytes : Bytes,
  global_mask : Bytes,
  include_global : Bool,
  tags : Array[Bytes],
) -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(layer_info_bytes)
  if include_global {
    w.write_u32_be_i32(global_mask.length())
    w.write_bytes(global_mask)
  }
  for tag in tags {
    w.write_bytes(tag)
  }
  w.to_bytes()
}

///|
/// 解析 PSD 的 Layer and Mask。
fn parse_lam(data : Bytes) -> @layer.LayerAndMask {
  match @layer.LayerAndMask::parse(data, false, 0L) {
    Ok(v) => v
    Err(e) => abort("unexpected layer and mask error: \{e}")
  }
}

///|
/// 解析 PSB 的 Layer and Mask。
fn parse_lam_psb(data : Bytes) -> @layer.LayerAndMask {
  match @layer.LayerAndMask::parse(data, true, 0L) {
    Ok(v) => v
    Err(e) => abort("unexpected layer and mask error: \{e}")
  }
}

///|
/// 没有全局蒙版时，附加信息块紧跟在 Layer Info 之后。
test "omit_global_mask" {
  let info = layer_info([simple_record("A", 0, 3)], 1, b"", false)
  let data = lam_bytes(info, b"", false, [
    tagged_data("lyid", u32_bytes(11), false),
  ])
  let lam = parse_lam(data)
  inspect(lam.layer_count(), content="1")
  inspect(lam.global_mask().is_present(), content="false")
  inspect(lam.additional_blocks().count(), content="1")
  inspect(lam.is_from_layer_tag(), content="false")
}

///|
/// 长度为 0 的全局蒙版块表示「没有蒙版」，不能吞掉后面的附加信息块。
test "zero_length_global_mask" {
  let info = layer_info([simple_record("A", 0, 3)], 1, b"", false)
  let data = lam_bytes(info, b"", true, [
    tagged_data("lyid", u32_bytes(12), false),
  ])
  let lam = parse_lam(data)
  inspect(lam.global_mask().is_present(), content="false")
  inspect(lam.additional_blocks().count(), content="1")
}

///|
/// 13 字节的全局蒙版头：颜色空间、4 个分量、不透明度、类型。
test "parse_global_mask_fields" {
  let gm = @io.Writer::new()
  gm.write_u16_be(2)
  gm.write_u16_be(1)
  gm.write_u16_be(2)
  gm.write_u16_be(3)
  gm.write_u16_be(4)
  gm.write_u16_be(50)
  gm.write_u8(1)
  let gm_bytes = gm.to_bytes()
  let info = layer_info([simple_record("A", 0, 3)], 1, b"", false)
  let lam = parse_lam(lam_bytes(info, gm_bytes, true, []))
  let mask = lam.global_mask()
  inspect(mask.is_present(), content="true")
  inspect(mask.overlay_color_space(), content="2")
  inspect(mask.color_components().length(), content="4")
  inspect(mask.color_components()[3], content="4")
  inspect(mask.opacity(), content="50")
  inspect(mask.kind(), content="1")
}

///|
/// 主 Layer Info 为空时，从 `Lr16` 块恢复图层。
test "lr16_fallback" {
  let embedded = layer_info_body([simple_record("Embedded", 0, 3)], 1, b"")
  let data = lam_bytes(u32_bytes(0), b"", false, [
    tagged_data("Lr16", embedded, false),
  ])
  let lam = parse_lam(data)
  inspect(lam.layer_count(), content="1")
  inspect(lam.is_from_layer_tag(), content="true")
  inspect(lam.layer_info().layers()[0].name(), content="Embedded")
}

///|
/// PSB 下主 Layer Info 长度是 8 字节，`Lr16` 的长度字段也是 8 字节。
test "lr16_fallback_psb" {
  let record = record_with(
    "Embedded",
    0,
    [(0, 0L), (1, 0L), (2, 0L)],
    b"",
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    true,
  )
  let embedded = layer_info_body([record], 1, b"")
  let data = lam_bytes(u64_bytes(0L), b"", false, [
    tagged_data("Lr16", embedded, true),
  ])
  let lam = parse_lam_psb(data)
  inspect(lam.layer_count(), content="1")
  inspect(lam.is_from_layer_tag(), content="true")
}

///|
/// 完全空的分区（没有图层也没有蒙版）。
test "empty_section" {
  let lam = parse_lam(b"")
  inspect(lam.layer_count(), content="0")
  inspect(lam.global_mask().is_present(), content="false")
  inspect(lam.additional_blocks().count(), content="0")
}

///|
/// 合并透明信息：`Mtrn` 块或负图层计数都能识别。
test "merged_transparency_detection" {
  let data = lam_bytes(layer_info([], 0, b"", false), b"", false, [
    tagged_data("Mtrn", b"\x01", false),
  ])
  let lam = parse_lam(data)
  assert_eq(lam.merged_transparency_tag(), Some("Mtrn"))
  assert_true(lam.has_merged_transparency())
  let plain = parse_lam(
    lam_bytes(layer_info([], 0, b"", false), b"", false, []),
  )
  assert_eq(plain.merged_transparency_tag(), None)
  assert_false(plain.has_merged_transparency())
}
