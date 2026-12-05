///|
/// 描述文件测试：解析语法、生成文档、组结构、文字与调整层。
fn build_from(text : String) -> Bytes {
  let spec = @build.parse_spec(text).unwrap()
  @build.build_document(spec).unwrap()
}

///|
fn lam_of(bytes : Bytes) -> @layer.LayerAndMask {
  let layout = @header.SectionLayout::parse(bytes).unwrap()
  @layer.LayerAndMask::parse(layout.layer_and_mask.slice(bytes), false, 0L).unwrap()
}

///|
let basic_spec : String = "canvas 8 6\nmode rgb\nlayer Background 0 0 8 6 10 20 30 255\n"

///|
test "build/parse_basic" {
  let spec = @build.parse_spec(basic_spec).unwrap()
  assert_eq(spec.width(), 8)
  assert_eq(spec.height(), 6)
  assert_false(spec.is_psb())
  assert_eq(spec.items().length(), 1)
}

///|
test "build/missing_canvas" {
  let result = @build.parse_spec("layer A 0 0 1 1 0 0 0 255\n")
  assert_true(
    match result {
      Err(_) => true
      Ok(_) => false
    },
  )
}

///|
test "build/unknown_command" {
  let result = @build.parse_spec("canvas 1 1\nnope 1\n")
  assert_true(
    match result {
      Err(_) => true
      Ok(_) => false
    },
  )
}

///|
test "build/reject_depth16" {
  let result = @build.parse_spec("canvas 1 1\ndepth 16\n")
  assert_true(
    match result {
      Err(_) => true
      Ok(_) => false
    },
  )
}

///|
test "build/rgb_document" {
  let bytes = build_from(basic_spec)
  let header = @header.FileHeader::parse(bytes).unwrap()
  assert_eq(header.width, 8)
  assert_eq(header.height, 6)
  assert_eq(header.channels, 3)
  let layout = @header.SectionLayout::parse(bytes).unwrap()
  assert_true(layout.is_consistent())
  let lam = lam_of(bytes)
  assert_eq(lam.layer_count(), 1)
  let record = lam.layer_info().layers()[0]
  assert_eq(record.rect().width(), 8)
  assert_eq(record.channels().length(), 4)
}

///|
test "build/psb_document" {
  let bytes = build_from("format psb\ncanvas 3 2\nlayer A 0 0 3 2 0 0 0 255\n")
  let header = @header.FileHeader::parse(bytes).unwrap()
  assert_true(header.is_psb())
  let layout = @header.SectionLayout::parse(bytes).unwrap()
  assert_true(layout.is_consistent())
  let report = @validate.validate(bytes)
  assert_eq(report.error_count(), 0)
  assert_eq(report.warning_count(), 0)
}

///|
test "build/group_tree" {
  let text = "canvas 4 4\n" +
    "layer Base 0 0 4 4 0 0 0 255\n" +
    "group G open\n" +
    "layer A 0 0 2 2 255 0 0 255\n" +
    "layer B 1 1 2 2 0 255 0 255\n" +
    "endgroup\n"
  let bytes = build_from(text)
  let lam = lam_of(bytes)
  assert_eq(lam.layer_count(), 5)
  let tree = @layer.LayerTree::build(lam.layer_info().layers())
  assert_false(tree.is_degraded())
  assert_eq(tree.root_count(), 2)
  assert_eq(tree.leaf_count(), 3)
  assert_eq(tree.roots()[1].child_count(), 2)
}

///|
test "build/text_layer" {
  let text = "canvas 10 10\n" +
    "text Title 0 0 10 4 \"Hi (there)\" font=Arial size=18 color=255,255,255\n"
  let bytes = build_from(text)
  let lam = lam_of(bytes)
  let record = lam.layer_info().layers()[0]
  assert_eq(record.name(), "Title")
  let tool = @text.TypeTool::from_record(record).unwrap().unwrap()
  assert_eq(tool.text(), Some("Hi (there)"))
  assert_eq(tool.bounds(), (0, 0, 10, 4))
  let sizes = tool.style_values("FontSize")
  assert_eq(sizes.length(), 1)
  assert_eq(sizes[0], 18.0)
  let fonts = tool.font_names()
  assert_eq(fonts.length(), 1)
  assert_eq(fonts[0], "Arial")
}

///|
test "build/solid_adjustment" {
  let text = "canvas 4 4\nadjustment Fill 0 0 4 4 kind=solid color=10,20,30\n"
  let bytes = build_from(text)
  let lam = lam_of(bytes)
  let record = lam.layer_info().layers()[0]
  let tag = record.find_tag("SoCo").unwrap()
  let block = @descriptor.DescriptorBlock::parse(tag.data()).unwrap()
  assert_eq(block.descriptor().class_id(), "SoCo")
  let color = block.descriptor().get("Clr ").unwrap().as_descriptor().unwrap()
  assert_eq(color.class_id(), "RGBC")
}

///|
test "build/brightness_adjustment" {
  let text = "canvas 4 4\nadjustment Bright 0 0 4 4 kind=brightness brightness=20 contrast=10\n"
  let bytes = build_from(text)
  let lam = lam_of(bytes)
  let record = lam.layer_info().layers()[0]
  let tag = record.find_tag("brit").unwrap()
  assert_eq(tag.data().length(), 8)
}

///|
test "build/reject_invalid_blend" {
  let result = @build.parse_spec(
    "canvas 1 1\nlayer A 0 0 1 1 0 0 0 255 blend=hlit\n",
  )
  assert_true(
    match result {
      Err(_) => true
      Ok(_) => false
    },
  )
}

///|
test "build/accept_valid_blend" {
  let bytes = build_from("canvas 1 1\nlayer A 0 0 1 1 0 0 0 255 blend=hLit\n")
  let report = @validate.validate(bytes)
  assert_eq(report.error_count(), 0)
}

///|
test "build/check_generated_file" {
  let bytes = build_from(
    "canvas 6 4\nlayer A 0 0 6 4 1 2 3 255\nlayer B 1 1 2 2 9 9 9 128\n",
  )
  let report = @validate.validate(bytes)
  assert_false(report.has_errors())
}
