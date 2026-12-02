///|
/// EngineData 与 TySh 测试：手工拼出含转义字符串、样式段与字体的最小数据。

///|
fn utf16(w : @io.Writer, s : String) -> Unit {
  w.write_bytes(@utf16.encode(s, bom=false, endianness=@utf16.Big))
}

///|
fn engine_bytes() -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(b"<<\n/EngineDict\n<<\n/Editor\n<<\n/Text (")
  w.write_bytes(b"\xfe\xff")
  utf16(w, "Hi\\)")
  w.write_bytes(
    b")\n>>\n/StyleRun\n<<\n/RunArray [\n<<\n/StyleSheet\n<<\n/StyleSheetData\n<<\n",
  )
  w.write_bytes(
    b"/FontSize 30\n/Tracking -0.5\n/FillColor\n<<\n/Values [ 1 0.5 0.25 0.1 ]\n>>\n",
  )
  w.write_bytes(
    b">>\n>>\n>>\n]\n>>\n>>\n/DocumentResources\n<<\n/FontSet [\n<<\n/Name (",
  )
  w.write_bytes(b"\xfe\xff")
  utf16(w, "HelveticaNeue")
  w.write_bytes(b")\n>>\n]\n>>\n>>")
  w.to_bytes()
}

///|
fn descriptor_with_engine(w : @io.Writer) -> Unit {
  w.write_unicode_string("\u{0000}")
  w.write_u32_be(0L)
  w.write_bytes(b"null")
  w.write_u32_be(1L)
  w.write_u32_be(10L)
  w.write_bytes(b"EngineData")
  w.write_bytes(b"tdta")
  let engine = engine_bytes()
  w.write_u32_be(engine.length().to_int64())
  w.write_bytes(engine)
}

///|
test "text/engine_data" {
  let dict = match @text.EngineData::parse(engine_bytes()) {
    Ok(v) => v
    Err(e) => abort("parse failed: \{e}")
  }
  assert_eq(
    dict.lookup(["EngineDict", "Editor", "Text"]).unwrap().as_text(),
    Some("Hi)"),
  )
  let runs = match dict.lookup(["EngineDict", "StyleRun", "RunArray"]) {
    Some(v) => v.as_list().unwrap()
    None => abort("no runs")
  }
  let style = runs[0]
    .as_dictionary()
    .unwrap()
    .lookup(["StyleSheet", "StyleSheetData"])
    .unwrap()
    .as_dictionary()
    .unwrap()
  assert_eq(style.number_value("FontSize"), Some(30.0))
  assert_eq(style.number_value("Tracking"), Some(-0.5))
  let color = style.lookup(["FillColor", "Values"]).unwrap().as_list().unwrap()
  assert_eq(color.length(), 4)
  assert_eq(color[1].as_number(), Some(0.5))
  let fonts = dict
    .lookup(["DocumentResources", "FontSet"])
    .unwrap()
    .as_list()
    .unwrap()
  assert_eq(
    fonts[0].as_dictionary().unwrap().text_value("Name"),
    Some("HelveticaNeue"),
  )
}

///|
test "text/tysh" {
  let w = @io.Writer::new()
  w.write_u16_be(1)
  w.write_bytes(b"\x3f\xf0\x00\x00\x00\x00\x00\x00")
  w.write_bytes(b"\x00\x00\x00\x00\x00\x00\x00\x00")
  w.write_bytes(b"\x00\x00\x00\x00\x00\x00\x00\x00")
  w.write_bytes(b"\x3f\xf0\x00\x00\x00\x00\x00\x00")
  w.write_bytes(b"\x40\x24\x00\x00\x00\x00\x00\x00")
  w.write_bytes(b"\x40\x34\x00\x00\x00\x00\x00\x00")
  w.write_u16_be(50)
  w.write_u32_be(16L)
  descriptor_with_engine(w)
  w.write_u16_be(1)
  w.write_u32_be(16L)
  w.write_unicode_string("\u{0000}")
  w.write_u32_be(0L)
  w.write_bytes(b"null")
  w.write_u32_be(0L)
  w.write_u32_be_i32(1)
  w.write_u32_be_i32(2)
  w.write_u32_be_i32(3)
  w.write_u32_be_i32(4)
  let tool = match @text.TypeTool::parse(w.to_bytes()) {
    Ok(v) => v
    Err(_) => abort("parse failed")
  }
  assert_eq(tool.version(), 1)
  assert_eq(tool.text_version(), 50)
  assert_eq(tool.bounds(), (1, 2, 3, 4))
  assert_eq(tool.text(), Some("Hi)"))
  assert_eq(tool.transform()[4], 10.0)
  assert_eq(tool.style_values("FontSize"), [30.0])
  assert_eq(tool.font_names(), ["HelveticaNeue"])
  assert_eq(tool.fill_colors().length(), 1)
}
