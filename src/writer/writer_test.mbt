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
