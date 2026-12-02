///|
/// 写盘测试：从零生成 → 解析 → 再写回，覆盖 PSD / PSB 与图层组标记。

///|
fn rgba_2x2() -> Bytes {
  b"\xff\x00\x00\xff\x00\xff\x00\x80\x00\x00\xff\xff\xff\xff\xff\x00"
}

///|
fn header_of(version : Int32) -> @header.FileHeader {
  @header.FileHeader::new(
    version,
    4,
    2,
    2,
    @spec.Depth::Bit8,
    @spec.ColorMode::Rgb,
  )
}

///|
fn build_document(version : Int32) -> Bytes {
  let rgba = rgba_2x2()
  let layer = @writer.LayerSpec::new("Layer 1", 0, 0, 2, 2)
  let _ = layer.set_rgba8(rgba)
  let stack = @writer.LayerStack::new()
  stack.add(layer)
  let layer_and_mask = stack.to_bytes(version == 2)
  let resource = @resource.ImageResource::new(
    @spec.signature_resource, 1005, "res", b"\x00\x48\x00\x00\x00\x01\x00\x01",
  )
  let image = @writer.raw_image_data(@writer.split_rgba8(rgba, 2, 2))
  @writer.Document::new(
    header_of(version),
    b"",
    [resource],
    Some(layer_and_mask),
    image,
  ).to_bytes()
}

///|
test "writer/new_document_round_trip" {
  let bytes = build_document(1)
  let header = @header.FileHeader::parse(bytes).unwrap()
  assert_eq(header.height, 2)
  assert_eq(header.width, 2)
  assert_eq(header.channels, 4)
  let layout = @header.SectionLayout::parse(bytes).unwrap()
  assert_true(layout.is_consistent())
  let resources = @resource.ImageResources::parse(
    layout.image_resources.slice(bytes),
  ).unwrap()
  assert_eq(resources.count(), 1)
  assert_eq(resources.items()[0].id, 1005)
  assert_eq(resources.items()[0].name, "res")
  let lam = @layer.LayerAndMask::parse(
    layout.layer_and_mask.slice(bytes),
    false,
    layout.layer_and_mask.offset,
  ).unwrap()
  assert_eq(lam.layer_count(), 1)
  let record = lam.layer_info().layers()[0]
  assert_eq(record.name(), "Layer 1")
  assert_eq(record.rect().width(), 2)
  assert_eq(record.channels().length(), 4)
  let expected = [
    b"\xff\x00\x00\xff", b"\x00\xff\x00\xff", b"\x00\x00\xff\xff", b"\xff\x80\xff\x00",
  ]
  for i in 0..<4 {
    let channel = record.channels()[i]
    let data = @channel.ChannelData::decode(
      lam.layer_info().channel_data(channel).unwrap(),
      2,
      2,
      @spec.Depth::Bit8,
      false,
    ).unwrap()
    assert_eq(data.bytes(), expected[i])
  }
}

///|
test "writer/psb_round_trip" {
  let bytes = build_document(2)
  let header = @header.FileHeader::parse(bytes).unwrap()
  assert_true(header.is_psb())
  let layout = @header.SectionLayout::parse(bytes).unwrap()
  assert_true(layout.is_consistent())
  let lam = @layer.LayerAndMask::parse(
    layout.layer_and_mask.slice(bytes),
    true,
    0L,
  ).unwrap()
  assert_eq(lam.layer_count(), 1)
  let channel = lam.layer_info().layers()[0].channels()[0]
  let data = @channel.ChannelData::decode(
    lam.layer_info().channel_data(channel).unwrap(),
    2,
    2,
    @spec.Depth::Bit8,
    true,
  ).unwrap()
  assert_eq(data.bytes(), b"\xff\x00\x00\xff")
}

///|
test "writer/reparse_and_rewrite" {
  let bytes = build_document(1)
  let layout = @header.SectionLayout::parse(bytes).unwrap()
  let lam = @layer.LayerAndMask::parse(
    layout.layer_and_mask.slice(bytes),
    false,
    0L,
  ).unwrap()
  let rewritten = @writer.write_layer_and_mask(lam, false).unwrap()
  let again = @layer.LayerAndMask::parse(rewritten, false, 0L).unwrap()
  assert_eq(again.layer_count(), 1)
  assert_eq(again.layer_info().layers()[0].name(), "Layer 1")
  let before = lam.layer_info().layers()[0].channels()[0]
  let after = again.layer_info().layers()[0].channels()[0]
  assert_eq(
    again.layer_info().channel_data(after),
    lam.layer_info().channel_data(before),
  )
  let image = layout.image_data.slice(bytes)
  let doc = @writer.Document::new(
    @header.FileHeader::parse(bytes).unwrap(),
    b"",
    [],
    Some(rewritten),
    image,
  )
  let round = @header.SectionLayout::parse(doc.to_bytes()).unwrap()
  assert_true(round.is_consistent())
}

///|
test "writer/group_markers" {
  let stack = @writer.LayerStack::new()
  let group = @writer.LayerSpec::new("Group", 0, 0, 0, 0)
  group.set_group(1)
  stack.add(group)
  let inner = @writer.LayerSpec::new("Inner", 0, 0, 1, 1)
  let _ = inner.set_rgba8(b"\xff\x00\x00\xff")
  stack.add(inner)
  let end = @writer.LayerSpec::new("</Layer group>", 0, 0, 0, 0)
  end.set_group(3)
  stack.add(end)
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  assert_eq(lam.layer_count(), 3)
  let records = lam.layer_info().layers()
  assert_eq(records[0].section_divider(), Some(1))
  assert_eq(records[1].name(), "Inner")
  assert_eq(records[2].section_divider(), Some(3))
}

///|
test "writer/begin_end_group" {
  let stack = @writer.LayerStack::new()
  stack.begin_group("G", true)
  let inner = @writer.LayerSpec::new("Inner", 0, 0, 1, 1)
  let _ = inner.set_rgba8(b"\x00\xff\x00\xff")
  stack.add(inner)
  stack.end_group()
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  assert_eq(lam.layer_count(), 3)
  let tree = @layer.LayerTree::build(lam.layer_info().layers())
  assert_false(tree.is_degraded())
  assert_eq(tree.root_count(), 1)
  assert_eq(tree.leaf_count(), 1)
  assert_eq(tree.roots()[0].name(), "G")
  assert_eq(tree.roots()[0].child_count(), 1)
}

///|
test "writer/nested_groups" {
  let stack = @writer.LayerStack::new()
  stack.begin_group("Outer", true)
  stack.begin_group("Inner", false)
  let leaf = @writer.LayerSpec::new("Leaf", 0, 0, 1, 1)
  let _ = leaf.set_rgba8(b"\xff\xff\x00\xff")
  stack.add(leaf)
  stack.end_group()
  stack.end_group()
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  assert_eq(lam.layer_count(), 5)
  let tree = @layer.LayerTree::build(lam.layer_info().layers())
  assert_false(tree.is_degraded())
  assert_eq(tree.root_count(), 1)
  assert_eq(tree.leaf_count(), 1)
  assert_eq(tree.roots()[0].child_count(), 1)
}

///|
test "writer/text_layer_spec" {
  let layer = @writer.LayerSpec::new_text(
    "Title", "Hello", "Arial", 20.0, 1, 2, 30, 12, 1.0, 0.5, 0.0,
  )
  assert_true((layer.flags & 0x10) != 0)
  let stack = @writer.LayerStack::new()
  stack.add(layer)
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  let record = lam.layer_info().layers()[0]
  let tool = @text.TypeTool::from_record(record).unwrap().unwrap()
  assert_eq(tool.text(), Some("Hello"))
  assert_eq(tool.bounds(), (1, 2, 30, 12))
  let sizes = tool.style_values("FontSize")
  assert_eq(sizes.length(), 1)
  assert_eq(sizes[0], 20.0)
}

///|
test "writer/adjustment_layers" {
  let solid = @writer.LayerSpec::new_adjustment(
    "Fill",
    0,
    0,
    4,
    4,
    @writer.AdjustmentKind::SolidColor(1.0, 0.0, 0.0),
  )
  let stack = @writer.LayerStack::new()
  stack.add(solid)
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  let record = lam.layer_info().layers()[0]
  let tag = record.find_tag("SoCo").unwrap()
  let block = @descriptor.DescriptorBlock::parse(tag.data()).unwrap()
  assert_eq(block.descriptor().class_id(), "SoCo")
}

///|
test "writer/adjustment_brightness" {
  let layer = @writer.LayerSpec::new_adjustment(
    "Bright",
    0,
    0,
    2,
    2,
    @writer.AdjustmentKind::BrightnessContrast(20, -5),
  )
  let stack = @writer.LayerStack::new()
  stack.add(layer)
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  let record = lam.layer_info().layers()[0]
  let tag = record.find_tag("brit").unwrap()
  assert_eq(tag.data(), b"\x00\x14\xFF\xFB\x00\x00\x00\x00")
}

///|
test "writer/psb_long_tag_widths" {
  for
    key in [
      "lnk2", "lnk3", "lnkE", "pths", "artd", "cinf", "extd", "extn", "FELS",
    ] {
    assert_eq(@spec.tagged_block_length_width(key, true), 8)
    assert_eq(@spec.tagged_block_length_width(key, false), 4)
  }
  assert_eq(@spec.tagged_block_length_width("luni", true), 4)
}

///|
test "writer/psb_long_tag_roundtrip" {
  let w = @io.Writer::new()
  w.write_bytes(b"8B64")
  w.write_bytes(b"lnkE")
  w.write_u64_be(3L)
  w.write_bytes(b"\x01\x02\x03")
  w.write_u8(0)
  let blocks = @layer.TaggedBlocks::parse(w.to_bytes(), true, 0L).unwrap()
  assert_eq(blocks.items().length(), 1)
  assert_eq(blocks.items()[0].key(), "lnkE")
  assert_eq(blocks.items()[0].data(), b"\x01\x02\x03")
}

///|
test "writer/visibility_and_clipping" {
  let layer = @writer.LayerSpec::new("A", 0, 0, 1, 1)
  let _ = layer.set_rgba8(b"\x00\x00\x00\xff")
  layer.set_visible(false)
  layer.set_clipping(true)
  assert_true((layer.flags & 0x02) != 0)
  assert_eq(layer.clipping, 1)
  let stack = @writer.LayerStack::new()
  stack.add(layer)
  let lam = @layer.LayerAndMask::parse(stack.to_bytes(false), false, 0L).unwrap()
  let record = lam.layer_info().layers()[0]
  assert_false(record.is_visible())
  assert_true(record.is_clipping())
}
