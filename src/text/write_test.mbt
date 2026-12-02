///|
/// EngineData 与 TySh 的构造测试。

///|
test "text/engine_roundtrip" {
  let engine = @text.build_text_engine("Hello", "Arial", 12.5, 1.0, 0.5, 0.25)
  let parsed = @text.EngineData::parse(engine.to_bytes()).unwrap()
  assert_eq(
    parsed.lookup(["EngineDict", "Editor", "Text"]).unwrap().as_text(),
    Some("Hello"),
  )
  let fonts = parsed
    .lookup(["DocumentResources", "FontSet"])
    .unwrap()
    .as_list()
    .unwrap()
  assert_eq(fonts.length(), 1)
  assert_eq(fonts[0].as_dictionary().unwrap().text_value("Name"), Some("Arial"))
}

///|
test "text/engine_escapes" {
  let engine = @text.build_text_engine("(a)\\b", "F", 10.0, 0.0, 0.0, 0.0)
  let parsed = @text.EngineData::parse(engine.to_bytes()).unwrap()
  assert_eq(
    parsed.lookup(["EngineDict", "Editor", "Text"]).unwrap().as_text(),
    Some("(a)\\b"),
  )
}

///|
test "text/engine_unicode" {
  let engine = @text.build_text_engine("月光", "Song", 24.0, 0.2, 0.4, 0.6)
  let parsed = @text.EngineData::parse(engine.to_bytes()).unwrap()
  assert_eq(
    parsed.lookup(["EngineDict", "Editor", "Text"]).unwrap().as_text(),
    Some("月光"),
  )
}

///|
test "text/tysh_build_parse" {
  let bytes = @text.build_type_tool(
    "Title", "Arial", 18.0, 1, 2, 40, 20, 1.0, 0.0, 0.0,
  )
  let tool = @text.TypeTool::parse(bytes).unwrap()
  assert_eq(tool.version(), 1)
  assert_eq(tool.text_version(), 50)
  assert_eq(tool.text(), Some("Title"))
  assert_eq(tool.bounds(), (1, 2, 40, 20))
  let sizes = tool.style_values("FontSize")
  assert_eq(sizes.length(), 1)
  assert_eq(sizes[0], 18.0)
  let colors = tool.fill_colors()
  assert_eq(colors.length(), 1)
  assert_eq(colors[0].length(), 4)
  assert_eq(colors[0][0], 1.0)
}

///|
test "text/tysh_transform" {
  let bytes = @text.build_type_tool("A", "F", 10.0, 3, 5, 30, 25, 0.0, 0.0, 0.0)
  let tool = @text.TypeTool::parse(bytes).unwrap()
  let matrix = tool.transform()
  assert_eq(matrix.length(), 6)
  assert_eq(matrix[0], 1.0)
  assert_eq(matrix[4], 3.0)
  assert_eq(matrix[5], 5.0)
}
