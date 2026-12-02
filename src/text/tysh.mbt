///|
/// `TySh`（文字图层对象设置）的解析。
///
/// 布局（全部大端）：
/// - 版本 u16（通常 1）
/// - 变换矩阵 6 × f64（xx, xy, yx, yy, tx, ty）
/// - 文本版本 u16（50）
/// - 文本描述符块（u32 版本 + 描述符）
/// - 变形版本 u16（1）
/// - 变形描述符块
/// - 边界 4 × i32（left, top, right, bottom）
///
/// 文字内容与样式在文本描述符的 `EngineData` 键里，是原始字节。
pub struct TypeTool {
  version : Int32
  transform : Array[Double]
  text_version : Int32
  descriptor : @descriptor.Descriptor
  warp : @descriptor.Descriptor
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
  engine : EngineData?
}

///|
/// 解析一个 `TySh` 块的数据部分。
pub fn TypeTool::parse(data : Bytes) -> Result[TypeTool, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let version = match cur.read_u16_be() {
    None => return Err(fail("缺版本号"))
    Some(v) => v
  }
  let transform : Array[Double] = []
  for _ in 0..<6 {
    match cur.read_f64_be() {
      None => return Err(fail("缺变换矩阵"))
      Some(v) => transform.push(v)
    }
  }
  let text_version = match cur.read_u16_be() {
    None => return Err(fail("缺文本版本号"))
    Some(v) => v
  }
  let block = match @descriptor.DescriptorBlock::read(cur) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match cur.read_u16_be() {
    None => return Err(fail("缺变形版本号"))
    Some(_) => ()
  }
  let warp = match @descriptor.DescriptorBlock::read(cur) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (left, top, right, bottom) = match read_bounds(cur) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let engine = match block.descriptor().get("EngineData") {
    Some(value) =>
      match value.as_raw() {
        Some(raw) =>
          match EngineData::parse(raw) {
            Ok(dict) => Some(dict)
            Err(_) => None
          }
        None => None
      }
    None => None
  }
  Ok({
    version,
    transform,
    text_version,
    descriptor: block.descriptor(),
    warp: warp.descriptor(),
    left,
    top,
    right,
    bottom,
    engine,
  })
}

///|
/// 从图层记录读文字图层；不是文字图层返回 `None`。
pub fn TypeTool::from_record(
  record : @layer.LayerRecord,
) -> Result[TypeTool?, @error.PsdError] {
  match record.find_tag("TySh") {
    None => Ok(None)
    Some(tag) =>
      match TypeTool::parse(tag.data()) {
        Ok(v) => Ok(Some(v))
        Err(e) => Err(e)
      }
  }
}

///|
/// 版本号（通常 1）。
pub fn TypeTool::version(self : TypeTool) -> Int32 {
  self.version
}

///|
/// 变换矩阵（xx, xy, yx, yy, tx, ty）。
pub fn TypeTool::transform(self : TypeTool) -> Array[Double] {
  self.transform
}

///|
/// 文本版本号（通常 50）。
pub fn TypeTool::text_version(self : TypeTool) -> Int32 {
  self.text_version
}

///|
/// 文字包围盒（left, top, right, bottom）。
pub fn TypeTool::bounds(self : TypeTool) -> (Int32, Int32, Int32, Int32) {
  (self.left, self.top, self.right, self.bottom)
}

///|
/// 文本描述符本体。
pub fn TypeTool::descriptor(self : TypeTool) -> @descriptor.Descriptor {
  self.descriptor
}

///|
/// 变形描述符本体。
pub fn TypeTool::warp(self : TypeTool) -> @descriptor.Descriptor {
  self.warp
}

///|
/// 解析后的 EngineData；解析失败（或没有该键）时为 `None`。
pub fn TypeTool::engine(self : TypeTool) -> EngineData? {
  self.engine
}

///|
/// 文字内容（`EngineDict/Editor/Text`）。
pub fn TypeTool::text(self : TypeTool) -> String? {
  match self.engine {
    None => None
    Some(engine) =>
      match engine.lookup(["EngineDict", "Editor", "Text"]) {
        Some(value) => value.as_text()
        None => None
      }
  }
}

///|
/// 逐段样式（`EngineDict/StyleRun/RunArray/*/StyleSheet/StyleSheetData`）。
///
/// 字号、字距、行距、对齐、颜色都在这层字典里。
pub fn TypeTool::style_runs(self : TypeTool) -> Array[EngineData] {
  let out : Array[EngineData] = []
  let engine = match self.engine {
    None => return out
    Some(e) => e
  }
  let runs = match engine.lookup(["EngineDict", "StyleRun", "RunArray"]) {
    Some(value) =>
      match value.as_list() {
        Some(items) => items
        None => return out
      }
    None => return out
  }
  for run in runs {
    let run_dict = match run.as_dictionary() {
      Some(d) => d
      None => continue
    }
    let data = match run_dict.lookup(["StyleSheet", "StyleSheetData"]) {
      Some(value) =>
        match value.as_dictionary() {
          Some(d) => d
          None => continue
        }
      None => continue
    }
    out.push(data)
  }
  out
}

///|
/// 收集各段样式里的同名数值（如 `FontSize`、`Tracking`、`Leading`）。
pub fn TypeTool::style_values(self : TypeTool, key : String) -> Array[Double] {
  let out : Array[Double] = []
  for run in self.style_runs() {
    match run.number_value(key) {
      Some(v) => out.push(v)
      None => ()
    }
  }
  out
}

///|
/// 各段填充色（`FillColor/Values`，ARGB 0–1）。
pub fn TypeTool::fill_colors(self : TypeTool) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = []
  for run in self.style_runs() {
    match run.lookup(["FillColor", "Values"]) {
      Some(value) =>
        match value.as_list() {
          Some(items) => {
            let color : Array[Double] = []
            for item in items {
              match item.as_number() {
                Some(v) => color.push(v)
                None => ()
              }
            }
            out.push(color)
          }
          None => ()
        }
      None => ()
    }
  }
  out
}

///|
/// 文档字体列表（`DocumentResources/FontSet/*/Name`）。
pub fn TypeTool::font_names(self : TypeTool) -> Array[String] {
  let out : Array[String] = []
  let engine = match self.engine {
    None => return out
    Some(e) => e
  }
  let fonts = match engine.lookup(["DocumentResources", "FontSet"]) {
    Some(value) =>
      match value.as_list() {
        Some(items) => items
        None => return out
      }
    None => return out
  }
  for font in fonts {
    match font.as_dictionary() {
      Some(dict) =>
        match dict.text_value("Name") {
          Some(name) => out.push(name)
          None => ()
        }
      None => ()
    }
  }
  out
}

///|
/// 读 4 个 i32 边界。
fn read_bounds(
  cur : @io.Reader,
) -> Result[(Int32, Int32, Int32, Int32), @error.PsdError] {
  let left = match cur.read_i32_be() {
    None => return Err(fail("缺边界"))
    Some(v) => v
  }
  let top = match cur.read_i32_be() {
    None => return Err(fail("缺边界"))
    Some(v) => v
  }
  let right = match cur.read_i32_be() {
    None => return Err(fail("缺边界"))
    Some(v) => v
  }
  let bottom = match cur.read_i32_be() {
    None => return Err(fail("缺边界"))
    Some(v) => v
  }
  Ok((left, top, right, bottom))
}

///|
fn fail(message : String) -> @error.PsdError {
  @error.PsdError::Malformed("TySh: \{message}")
}
