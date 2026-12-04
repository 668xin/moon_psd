///|
/// 附加信息块语义分派测试。
///
/// 分派只影响展示与便捷访问；未知 tag 仍然原样保留。

///|
/// 取第一个块。
fn first_block(data : Bytes) -> @layer.TaggedBlock {
  parse_tags(data).items()[0]
}

///|
/// 常见 tag 到类别的映射。
test "tag_kind_dispatch" {
  inspect(
    first_block(tagged_data("luni", unicode_bytes("名"), false)).kind() ==
    @layer.TagKind::UnicodeName,
    content="true",
  )
  inspect(
    first_block(tagged_data("lsct", u32_bytes(1), false)).kind() ==
    @layer.TagKind::SectionDivider,
    content="true",
  )
  inspect(
    first_block(tagged_data("lsdk", u32_bytes(2), false)).kind() ==
    @layer.TagKind::SectionDividerNested,
    content="true",
  )
  inspect(
    first_block(tagged_data("lyid", u32_bytes(7), false)).kind() ==
    @layer.TagKind::LayerId,
    content="true",
  )
  inspect(
    first_block(tagged_data("lnsr", b"GRAY", false)).kind() ==
    @layer.TagKind::LayerNameSource,
    content="true",
  )
  inspect(
    first_block(tagged_data("clbl", b"\x01", false)).kind() ==
    @layer.TagKind::BlendClipped,
    content="true",
  )
  inspect(
    first_block(tagged_data("infx", b"\x00", false)).kind() ==
    @layer.TagKind::BlendInterior,
    content="true",
  )
  inspect(
    first_block(tagged_data("knko", b"\x01", false)).kind() ==
    @layer.TagKind::Knockout,
    content="true",
  )
  inspect(
    first_block(tagged_data("lspf", u32_bytes(13), false)).kind() ==
    @layer.TagKind::ProtectionFlags,
    content="true",
  )
  inspect(
    first_block(tagged_data("lclr", b"\x00\x00\x00\x00\x00\x00\x00\x00", false)).kind() ==
    @layer.TagKind::LayerColor,
    content="true",
  )
  inspect(
    first_block(tagged_data("fxrp", b"\x00\x00\x00\x00\x00\x00\x00\x00", false)).kind() ==
    @layer.TagKind::ReferencePoint,
    content="true",
  )
  inspect(
    first_block(tagged_data("vmsk", b"\x00", false)).kind() ==
    @layer.TagKind::VectorMask,
    content="true",
  )
  inspect(
    first_block(tagged_data("vscg", b"\x00", false)).kind() ==
    @layer.TagKind::VectorStroke,
    content="true",
  )
  inspect(
    first_block(tagged_data("TySh", b"\x00", false)).kind() ==
    @layer.TagKind::TypeTool,
    content="true",
  )
  inspect(
    first_block(tagged_data("Lr16", b"\x00", false)).kind() ==
    @layer.TagKind::Layer16,
    content="true",
  )
  inspect(
    first_block(tagged_data("Lr32", b"\x00", false)).kind() ==
    @layer.TagKind::Layer32,
    content="true",
  )
  inspect(
    first_block(tagged_data("zzzz", b"\x00", false)).kind() ==
    @layer.TagKind::Unknown,
    content="true",
  )
}

///|
/// 类别名与规范 tag。
test "tag_kind_names" {
  inspect(@layer.TagKind::UnicodeName.label(), content="unicode name")
  inspect(@layer.TagKind::UnicodeName.tag(), content="luni")
  inspect(@layer.TagKind::TypeTool.tag(), content="TySh")
  inspect(@layer.TagKind::Unknown.tag(), content="")
  inspect(@layer.TagKind::Unknown.label(), content="unknown")
}

///|
/// 布尔型 tag 的读取。
test "tag_boolean_accessors" {
  inspect(
    first_block(tagged_data("clbl", b"\x01", false)).blend_clipped(),
    content="true",
  )
  inspect(
    first_block(tagged_data("clbl", b"\x00", false)).blend_clipped(),
    content="false",
  )
  inspect(
    first_block(tagged_data("infx", b"\x01", false)).blend_interior(),
    content="true",
  )
  inspect(
    first_block(tagged_data("knko", b"\x01", false)).knockout(),
    content="true",
  )
}

///|
/// `lnsr` 的 4 字符来源。
test "tag_name_source" {
  inspect(
    first_block(tagged_data("lnsr", b"GRAY", false)).name_source() ==
    Some("GRAY"),
    content="true",
  )
  inspect(
    first_block(tagged_data("lnsr", b"GR", false)).name_source() == None,
    content="true",
  )
}

///|
/// `lspf` / `lclr` / `fxrp` / `lsdk` 的数值读取。
test "tag_numeric_accessors" {
  inspect(
    first_block(tagged_data("lspf", u32_bytes(13), false)).protection_flags() ==
    Some(13),
    content="true",
  )
  let color = first_block(
    tagged_data("lclr", b"\x00\x01\x00\x02\x00\x03\x00\x04", false),
  )
  match color.layer_color() {
    None => abort("expected layer color values")
    Some(values) => {
      inspect(values.length(), content="4")
      inspect(values[0], content="1")
      inspect(values[3], content="4")
    }
  }
  let point = first_block(
    tagged_data("fxrp", concat([u32_bytes(-5), u32_bytes(7)]), false),
  )
  match point.reference_point() {
    None => abort("expected a reference point")
    Some((x, y)) => {
      inspect(x, content="-5")
      inspect(y, content="7")
    }
  }
  inspect(
    first_block(tagged_data("lsdk", u32_bytes(1), false)).layer_subtype() ==
    Some(1),
    content="true",
  )
}

///|
/// 新分派的 tag 摘要。
test "tag_describe_new_kinds" {
  inspect(
    first_block(tagged_data("lnsr", b"GRAY", false)).describe(),
    content="lnsr \"GRAY\"",
  )
  inspect(
    first_block(tagged_data("clbl", b"\x01", false)).describe(),
    content="clbl true",
  )
  inspect(
    first_block(
      tagged_data("fxrp", concat([u32_bytes(1), u32_bytes(2)]), false),
    ).describe(),
    content="fxrp (1, 2)",
  )
  inspect(
    first_block(tagged_data("vmsk", b"\x00\x00", false)).describe(),
    content="vmsk (2 byte(s))",
  )
}

///|
/// `lfx2` 作为描述符块解析：能读到类名与参数，但不渲染效果。
test "layer_effects_descriptor" {
  let effects = @descriptor.Descriptor::new("Lefx")
  effects.put_bool("masterFXSwitch", true)
  // 真实 lfx2 是 8 字节头：外层版本号 + 描述符版本号，再接描述符。
  let payload = concat([
    u32_bytes(0),
    @descriptor.DescriptorBlock::to_bytes(16, effects),
  ])
  let block = first_block(tagged_data("lfx2", payload, false))
  assert_eq(block.kind(), @layer.TagKind::LayerEffects)
  match block.effects() {
    Some(Ok(parsed)) => {
      assert_eq(parsed.version(), 16)
      assert_eq(parsed.descriptor().class_id(), "Lefx")
      match parsed.descriptor().get("masterFXSwitch") {
        Some(_) => ()
        None => abort("缺少 masterFXSwitch")
      }
    }
    _ => abort("lfx2 应能解析为描述符块")
  }
  assert_true(
    first_block(tagged_data("luni", unicode_bytes("x"), false)).effects()
    is None,
  )
}

///|
/// 负数按有符号读取，不能变成 40 多亿。
test "tag_as_i32_negative" {
  inspect(
    first_block(tagged_data("abcd", u32_bytes(-1), false)).as_i32() == Some(-1),
    content="true",
  )
}
