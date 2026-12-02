///|
/// EngineData 与 `TySh` 的构造（解析方向见 `engine_data.mbt` / `tysh.mbt`）。
///
/// 生成的 EngineData 是 Photoshop 实际使用的标记文本：字典 `<< /Key value >>`、
/// 数组 `[ ... ]`、UTF-16BE 字符串 `(\\xFE\\xFF ... )`。写出的内容能被本项目
/// 的解析器读回，字段与 `TypeTool::text` / `style_values` / `font_names` 对应。

///|
/// 新建空字典。
pub fn EngineData::new() -> EngineData {
  { entries: [], }
}

///|
/// 追加或覆盖一个键值。
pub fn EngineData::put(
  self : EngineData,
  key : String,
  value : EngineValue,
) -> Unit {
  for i in 0..<self.entries.length() {
    if self.entries[i].0 == key {
      self.entries[i] = (key, value)
      return
    }
  }
  self.entries.push((key, value))
}

///|
/// 序列化成 EngineData 文本字节。
pub fn EngineData::to_bytes(self : EngineData) -> Bytes {
  let w = @io.Writer::new()
  write_dictionary(w, self)
  w.to_bytes()
}

///|
/// 写字典：`<<` + 每行 `/Key value` + `>>`。
fn write_dictionary(w : @io.Writer, dict : EngineData) -> Unit {
  w.write_bytes(b"<<\n")
  for entry in dict.entries {
    w.write_u8('/'.to_int())
    w.write_bytes(@io.string_to_latin1(entry.0))
    w.write_u8(' '.to_int())
    write_engine_value(w, entry.1)
    w.write_u8('\n'.to_int())
  }
  w.write_bytes(b">>\n")
}

///|
/// 写一个值。
fn write_engine_value(w : @io.Writer, value : EngineValue) -> Unit {
  match value {
    Text(s) => write_text_token(w, s)
    Number(v) => w.write_bytes(@io.string_to_latin1(fmt_double(v)))
    Integer(v) => w.write_bytes(@io.string_to_latin1(v.to_string()))
    Boolean(v) => w.write_bytes(if v { b"true" } else { b"false" })
    Dictionary(d) => write_dictionary(w, d)
    List(items) => {
      w.write_u8('['.to_int())
      for item in items {
        w.write_u8(' '.to_int())
        write_engine_value(w, item)
      }
      w.write_u8(' '.to_int())
      w.write_u8(']'.to_int())
    }
  }
}

///|
/// 写 UTF-16BE 字符串，转义 `(`, `)`, `\`。
fn write_text_token(w : @io.Writer, text : String) -> Unit {
  w.write_u8('('.to_int())
  w.write_u8(0xFE)
  w.write_u8(0xFF)
  let raw = @utf16.encode(text, bom=false, endianness=@utf16.Big)
  let mut i = 0
  while i + 1 < raw.length() {
    let unit = ((raw[i].to_int() & 0xFF) << 8) | (raw[i + 1].to_int() & 0xFF)
    if unit == 0x5C || unit == 0x28 || unit == 0x29 {
      w.write_u8(0x00)
      w.write_u8(0x5C)
    }
    w.write_u8((unit >> 8) & 0xFF)
    w.write_u8(unit & 0xFF)
    i += 2
  }
  w.write_u8(')'.to_int())
}

///|
/// 定点小数：保留 3 位，去掉多余的 0，但始终保留小数点，方便解析器区分整数。
fn fmt_double(value : Double) -> String {
  let mut scaled = (value * 1000.0 + 0.5).to_int()
  let mut sign = ""
  if scaled < 0 {
    sign = "-"
    scaled = -scaled
  }
  let whole = scaled / 1000
  let mut fraction = scaled % 1000
  let mut digits = 3
  while digits > 0 && fraction % 10 == 0 {
    fraction = fraction / 10
    digits -= 1
  }
  if digits == 0 {
    "\{sign}\{whole}.0"
  } else {
    let pad = if digits == 2 { "0" } else if digits == 1 { "00" } else { "" }
    "\{sign}\{whole}.\{pad}\{fraction}"
  }
}

///|
/// 构造一份文字图层用的 EngineData。
///
/// 覆盖 `EngineDict/Editor/Text`、`EngineDict/StyleRun/RunArray` 与
/// `DocumentResources/FontSet` 三处，正好是 `TypeTool` 提取内容、样式与字体
/// 所依赖的路径。
pub fn build_text_engine(
  text : String,
  font : String,
  size : Double,
  red : Double,
  green : Double,
  blue : Double,
) -> EngineData {
  let color = EngineData::new()
  color.put("Type", Integer(1L))
  color.put(
    "Values",
    List([Number(red), Number(green), Number(blue), Number(1.0)]),
  )
  let style = EngineData::new()
  style.put("Font", Integer(0L))
  style.put("FontSize", Number(size))
  style.put("FillColor", Dictionary(color))
  style.put("Tracking", Number(0.0))
  style.put("Leading", Number(0.0))
  style.put("HorizontalScale", Number(1.0))
  style.put("VerticalScale", Number(1.0))
  let style_sheet = EngineData::new()
  style_sheet.put("StyleSheetData", Dictionary(style))
  let run = EngineData::new()
  run.put("StyleSheet", Dictionary(style_sheet))
  let style_run = EngineData::new()
  style_run.put("RunArray", List([Dictionary(run)]))
  style_run.put("RunLengthArray", List([Integer(text.length().to_int64())]))
  let editor = EngineData::new()
  editor.put("Text", Text(text))
  let engine_dict = EngineData::new()
  engine_dict.put("Editor", Dictionary(editor))
  engine_dict.put("StyleRun", Dictionary(style_run))
  let font_entry = EngineData::new()
  font_entry.put("Name", Text(font))
  font_entry.put("Script", Integer(0L))
  font_entry.put("FontType", Integer(0L))
  font_entry.put("Synthetic", Integer(0L))
  let resources = EngineData::new()
  resources.put("FontSet", List([Dictionary(font_entry)]))
  let root = EngineData::new()
  root.put("EngineDict", Dictionary(engine_dict))
  root.put("DocumentResources", Dictionary(resources))
  root
}

///|
/// 构造 `TySh` 块的数据：版本、变换矩阵、文本描述符、变形描述符与边界。
///
/// `left/top/right/bottom` 是文档坐标系下的包围盒，也是图层矩形。
pub fn build_type_tool(
  text : String,
  font : String,
  size : Double,
  left : Int32,
  top : Int32,
  right : Int32,
  bottom : Int32,
  red : Double,
  green : Double,
  blue : Double,
) -> Bytes {
  let w = @io.Writer::new()
  w.write_u16_be(1)
  let matrix = [1.0, 0.0, 0.0, 1.0, left.to_double(), top.to_double()]
  for value in matrix {
    w.write_f64_be(value)
  }
  w.write_u16_be(50)
  let text_descriptor = @descriptor.Descriptor::new("null")
  text_descriptor.put_text("Txt ", text)
  text_descriptor.put_raw(
    "EngineData",
    build_text_engine(text, font, size, red, green, blue).to_bytes(),
  )
  w.write_bytes(@descriptor.DescriptorBlock::to_bytes(16, text_descriptor))
  w.write_u16_be(1)
  w.write_bytes(
    @descriptor.DescriptorBlock::to_bytes(
      16,
      @descriptor.Descriptor::new("warp"),
    ),
  )
  w.write_u32_be_i32(left)
  w.write_u32_be_i32(top)
  w.write_u32_be_i32(right)
  w.write_u32_be_i32(bottom)
  w.to_bytes()
}
