///|
/// 从描述文件生成 PSD / PSB。
///
/// 描述文件是面向人的纯文本，一行一条指令，`#` 之后是注释，
/// 名字与文字可用双引号包裹（因此可以包含空格）。坐标统一为
/// **左上角 (x, y) + 尺寸 (w, h)**，与图层记录里的矩形互相换算：
///
/// ```text
/// canvas 200 150          # 画布尺寸，必须
/// mode rgb                # rgb | gray
/// format psd              # psd | psb
/// background 32 32 32     # 合并图像底色；给 4 个分量即带 alpha
///
/// layer "背景" 0 0 200 150 32 32 32 255 opacity=255 blend=norm
/// group "Group 1" open
/// layer "Shape" 20 20 60 60 255 0 0 255
/// endgroup
/// text "Hello" 10 10 120 40 "Hello World" font=Arial size=24 color=255,255,255
/// adjustment "亮度" 0 0 200 150 kind=brightness brightness=20 contrast=10
/// ```
///
/// 只生成 8 位；16 / 32 位写盘靠 `LayerSpec::set_channel` 传入已编码通道，
/// 不在描述文件里表达。

///|
/// 解析后的描述文件。
pub(all) struct BuildSpec {
  mut width : Int32
  mut height : Int32
  mut depth : @spec.Depth
  mut color_mode : @spec.ColorMode
  mut psb : Bool
  /// 合并图像底色，按色彩模式的基础通道排列，可多带一个 alpha。
  mut background : Array[Int32]
  items : Array[BuildItem]
}

///|
/// 描述文件里的一行图层指令。
pub(all) enum BuildItem {
  Pixel(PixelLine)
  GroupOpen(String, Bool)
  GroupClose
  Text(TextLine)
  Adjustment(AdjustmentLine)
}

///|
/// 像素图层指令。
pub(all) struct PixelLine {
  name : String
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
  red : Int32
  green : Int32
  blue : Int32
  alpha : Int32
  opacity : Int32
  blend : String
  visible : Bool
  clipping : Bool
}

///|
/// 文字图层指令。
pub(all) struct TextLine {
  name : String
  text : String
  font : String
  size : Double
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
  red : Int32
  green : Int32
  blue : Int32
}

///|
/// 调整图层指令。
pub(all) struct AdjustmentLine {
  name : String
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
  solid : Bool
  red : Int32
  green : Int32
  blue : Int32
  brightness : Int32
  contrast : Int32
}

///|
/// 画布宽度。
pub fn BuildSpec::width(self : BuildSpec) -> Int32 {
  self.width
}

///|
/// 画布高度。
pub fn BuildSpec::height(self : BuildSpec) -> Int32 {
  self.height
}

///|
/// 色彩模式。
pub fn BuildSpec::color_mode(self : BuildSpec) -> @spec.ColorMode {
  self.color_mode
}

///|
/// 是否为 PSB。
pub fn BuildSpec::is_psb(self : BuildSpec) -> Bool {
  self.psb
}

///|
/// 图层指令列表。
pub fn BuildSpec::items(self : BuildSpec) -> Array[BuildItem] {
  self.items
}

///|
/// 解析描述文本。
pub fn parse_spec(text : String) -> Result[BuildSpec, @error.PsdError] {
  let spec : BuildSpec = {
    width: 0,
    height: 0,
    depth: @spec.Depth::Bit8,
    color_mode: @spec.ColorMode::Rgb,
    psb: false,
    background: [0, 0, 0],
    items: [],
  }
  let mut canvas_set = false
  let mut line_number = 0
  for line in text.split("\n") {
    line_number += 1
    let tokens = tokenize(line.to_owned())
    if tokens.length() == 0 {
      continue
    }
    match apply_line(spec, tokens) {
      Ok(has_canvas) => if has_canvas { canvas_set = true }
      Err(e) => {
        // 只取内层文案：`PsdError` 的 Show 会再加一层 "malformed structure:"。
        let detail = match e {
          @error.PsdError::Malformed(message) => message
          other => Show::to_string(other)
        }
        return Err(
          @error.PsdError::Malformed("build line \{line_number}: \{detail}"),
        )
      }
    }
  }
  if !canvas_set && (spec.width <= 0 || spec.height <= 0) {
    return Err(@error.PsdError::Malformed("build: 缺少 canvas 指令"))
  }
  if spec.width <= 0 || spec.height <= 0 {
    return Err(
      @error.PsdError::InvalidValue("build canvas", spec.width.to_int64()),
    )
  }
  if spec.depth != @spec.Depth::Bit8 {
    return Err(
      @error.PsdError::InvalidValue(
        "build depth",
        spec.depth.to_int().to_int64(),
      ),
    )
  }
  match spec.color_mode {
    @spec.ColorMode::Rgb | @spec.ColorMode::Grayscale => ()
    _ =>
      return Err(
        @error.PsdError::InvalidValue(
          "build color mode",
          spec.color_mode.to_int().to_int64(),
        ),
      )
  }
  Ok(spec)
}

///|
/// 应用一行指令。返回该行是否为 `canvas`。
fn apply_line(
  spec : BuildSpec,
  tokens : Array[String],
) -> Result[Bool, @error.PsdError] {
  let command = tokens[0]
  match command {
    "canvas" => {
      let width = match int_at(tokens, 1) {
        Some(v) => v
        None => return fail("canvas 需要宽高两个整数")
      }
      let height = match int_at(tokens, 2) {
        Some(v) => v
        None => return fail("canvas 需要宽高两个整数")
      }
      spec.width = width
      spec.height = height
      Ok(true)
    }
    "mode" => {
      let mode = match token_at(tokens, 1) {
        Some(v) => v
        None => return fail("mode 需要一个取值")
      }
      spec.color_mode = match mode {
        "rgb" => @spec.ColorMode::Rgb
        "gray" | "grayscale" => @spec.ColorMode::Grayscale
        _ => return fail("mode 只支持 rgb / gray")
      }
      Ok(false)
    }
    "format" => {
      let format = match token_at(tokens, 1) {
        Some(v) => v
        None => return fail("format 需要 psd 或 psb")
      }
      spec.psb = match format {
        "psd" => false
        "psb" => true
        _ => return fail("format 只支持 psd / psb")
      }
      Ok(false)
    }
    "depth" => {
      let depth = match int_at(tokens, 1) {
        Some(v) => v
        None => return fail("depth 需要一个整数")
      }
      spec.depth = match depth {
        8 => @spec.Depth::Bit8
        _ => return fail("depth 只支持 8")
      }
      Ok(false)
    }
    "background" => {
      let values : Array[Int32] = []
      for i in 1..<tokens.length() {
        match parse_int(tokens[i]) {
          Some(v) => values.push(v)
          None => return fail("background 分量必须是整数")
        }
      }
      if values.length() < 1 || values.length() > 4 {
        return fail("background 需要 1–4 个分量")
      }
      spec.background = values
      Ok(false)
    }
    "layer" => {
      let line = match parse_pixel(tokens) {
        Some(v) => {
          if !is_supported_blend(v.blend) {
            return fail(
              "blend 键无效：\{v.blend}（需为 PSD 混合键，如 norm、mul、scrn、hLit）",
            )
          }
          v
        }
        None =>
          return fail(
            "layer 语法：layer 名字 x y w h r g b [a] [opacity=] [blend=] [hidden] [clipping]",
          )
      }
      spec.items.push(Pixel(line))
      Ok(false)
    }
    "group" => {
      let name = match token_at(tokens, 1) {
        Some(v) => v
        None => return fail("group 需要一个名字")
      }
      let open = match token_at(tokens, 2) {
        Some("closed") => false
        _ => true
      }
      spec.items.push(GroupOpen(name, open))
      Ok(false)
    }
    "endgroup" => {
      spec.items.push(GroupClose)
      Ok(false)
    }
    "text" => {
      let line = match parse_text(tokens) {
        Some(v) => v
        None =>
          return fail(
            "text 语法：text 名字 x y w h 内容 [font=] [size=] [color=r,g,b]",
          )
      }
      spec.items.push(Text(line))
      Ok(false)
    }
    "adjustment" => {
      let line = match parse_adjustment(tokens) {
        Some(v) => v
        None =>
          return fail(
            "adjustment 语法：adjustment 名字 x y w h kind=solid|brightness",
          )
      }
      spec.items.push(Adjustment(line))
      Ok(false)
    }
    _ => fail("未知指令 \{command}")
  }
}

///|
/// 读取名字与矩形（x y w h）。
fn name_rect(tokens : Array[String]) -> (String, Int32, Int32, Int32, Int32)? {
  let name = match token_at(tokens, 1) {
    Some(v) => v
    None => return None
  }
  let x = match int_at(tokens, 2) {
    Some(v) => v
    None => return None
  }
  let y = match int_at(tokens, 3) {
    Some(v) => v
    None => return None
  }
  let w = match int_at(tokens, 4) {
    Some(v) => v
    None => return None
  }
  let h = match int_at(tokens, 5) {
    Some(v) => v
    None => return None
  }
  Some((name, x, y, w, h))
}

///|
/// 读取 `r,g,b` 三元组。
fn color_at(value : String) -> (Int32, Int32, Int32)? {
  let parts = split_char(value, ',')
  if parts.length() < 3 {
    return None
  }
  let red = match parse_int(parts[0]) {
    Some(v) => v
    None => return None
  }
  let green = match parse_int(parts[1]) {
    Some(v) => v
    None => return None
  }
  let blue = match parse_int(parts[2]) {
    Some(v) => v
    None => return None
  }
  Some((red, green, blue))
}

///|
/// `blend=` 可用的 PSD 混合键集合。3 字符形式写盘时由 4CC 补空格。
fn is_supported_blend(key : String) -> Bool {
  match key {
    "pass"
    | "norm"
    | "diss"
    | "dark"
    | "mul"
    | "idiv"
    | "lbrn"
    | "dkCl"
    | "lite"
    | "scrn"
    | "div"
    | "lddg"
    | "lgCl"
    | "over"
    | "sLit"
    | "hLit"
    | "vLit"
    | "lLit"
    | "pLit"
    | "hMix"
    | "diff"
    | "smud"
    | "fsub"
    | "fdiv"
    | "hue"
    | "sat"
    | "colr"
    | "lum" => true
    _ => false
  }
}

///|
/// 解析 `layer` 行。
fn parse_pixel(tokens : Array[String]) -> PixelLine? {
  if tokens.length() < 9 {
    return None
  }
  let (name, x, y, w, h) = match name_rect(tokens) {
    Some(v) => v
    None => return None
  }
  let red = match int_at(tokens, 6) {
    Some(v) => v
    None => return None
  }
  let green = match int_at(tokens, 7) {
    Some(v) => v
    None => return None
  }
  let blue = match int_at(tokens, 8) {
    Some(v) => v
    None => return None
  }
  let mut index = 9
  let mut alpha = 255
  match int_at(tokens, index) {
    Some(v) => {
      alpha = v
      index += 1
    }
    None => ()
  }
  let mut opacity = 255
  let mut blend = "norm"
  let mut visible = true
  let mut clipping = false
  while index < tokens.length() {
    let option = tokens[index]
    if option == "hidden" {
      visible = false
    } else if option == "clipping" {
      clipping = true
    } else {
      match split_option(option) {
        Some(("opacity", value)) =>
          opacity = match parse_int(value) {
            Some(v) => v
            None => return None
          }
        Some(("blend", value)) => blend = value
        _ => return None
      }
    }
    index += 1
  }
  Some({
    name,
    left: x,
    top: y,
    right: x + w,
    bottom: y + h,
    red,
    green,
    blue,
    alpha,
    opacity,
    blend,
    visible,
    clipping,
  })
}

///|
/// 解析 `text` 行。
fn parse_text(tokens : Array[String]) -> TextLine? {
  if tokens.length() < 7 {
    return None
  }
  let (name, x, y, w, h) = match name_rect(tokens) {
    Some(v) => v
    None => return None
  }
  let content = match token_at(tokens, 6) {
    Some(v) => v
    None => return None
  }
  let mut font = "Arial"
  let mut size = 24.0
  let mut red = 0
  let mut green = 0
  let mut blue = 0
  for i in 7..<tokens.length() {
    match split_option(tokens[i]) {
      Some(("font", value)) => font = value
      Some(("size", value)) =>
        size = match parse_double(value) {
          Some(v) => v
          None => return None
        }
      Some(("color", value)) => {
        let (r, g, b) = match color_at(value) {
          Some(v) => v
          None => return None
        }
        red = r
        green = g
        blue = b
      }
      _ => return None
    }
  }
  Some({
    name,
    text: content,
    font,
    size,
    left: x,
    top: y,
    right: x + w,
    bottom: y + h,
    red,
    green,
    blue,
  })
}

///|
/// 解析 `adjustment` 行。
fn parse_adjustment(tokens : Array[String]) -> AdjustmentLine? {
  if tokens.length() < 6 {
    return None
  }
  let (name, x, y, w, h) = match name_rect(tokens) {
    Some(v) => v
    None => return None
  }
  let mut solid = true
  let mut red = 255
  let mut green = 255
  let mut blue = 255
  let mut brightness = 0
  let mut contrast = 0
  for i in 6..<tokens.length() {
    match split_option(tokens[i]) {
      Some(("kind", value)) =>
        solid = match value {
          "solid" => true
          "brightness" => false
          _ => return None
        }
      Some(("brightness", value)) =>
        brightness = match parse_int(value) {
          Some(v) => v
          None => return None
        }
      Some(("contrast", value)) =>
        contrast = match parse_int(value) {
          Some(v) => v
          None => return None
        }
      Some(("color", value)) => {
        let (r, g, b) = match color_at(value) {
          Some(v) => v
          None => return None
        }
        red = r
        green = g
        blue = b
      }
      _ => return None
    }
  }
  Some({
    name,
    left: x,
    top: y,
    right: x + w,
    bottom: y + h,
    solid,
    red,
    green,
    blue,
    brightness,
    contrast,
  })
}

///|
/// 按描述生成完整的 PSD / PSB 字节流。
pub fn build_document(spec : BuildSpec) -> Result[Bytes, @error.PsdError] {
  if spec.width <= 0 ||
    spec.height <= 0 ||
    spec.width > 30_000 ||
    spec.height > 30_000 {
    return Err(
      @error.PsdError::InvalidValue("build canvas", spec.width.to_int64()),
    )
  }
  let base = spec.color_mode.base_channels()
  let with_alpha = spec.background.length() > base
  let channels = base + (if with_alpha { 1 } else { 0 })
  let stack = @writer.LayerStack::new()
  for item in spec.items {
    match item {
      Pixel(line) => {
        let layer = @writer.LayerSpec::new(
          line.name,
          line.top,
          line.left,
          line.bottom,
          line.right,
        )
        layer.set_opacity(clamp_byte(line.opacity))
        layer.set_blend(line.blend)
        layer.set_visible(line.visible)
        layer.set_clipping(line.clipping)
        let rgba = fill_rgba(
          line.right - line.left,
          line.bottom - line.top,
          line.red,
          line.green,
          line.blue,
          line.alpha,
        )
        if @spec.ColorMode::Rgb == spec.color_mode {
          match layer.set_rgba8(rgba) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
        } else {
          let gray = fill_plane(
            line.right - line.left,
            line.bottom - line.top,
            line.red,
          )
          layer.set_channel(@spec.channel_id_red, @channel.encode_raw(gray))
          let alpha = fill_plane(
            line.right - line.left,
            line.bottom - line.top,
            line.alpha,
          )
          layer.set_channel(
            @spec.channel_id_transparency,
            @channel.encode_raw(alpha),
          )
        }
        stack.add(layer)
      }
      GroupOpen(name, open) => stack.begin_group(name, open)
      GroupClose => stack.end_group()
      Text(line) =>
        stack.add(
          @writer.LayerSpec::new_text(
            line.name,
            line.text,
            line.font,
            line.size,
            line.left,
            line.top,
            line.right,
            line.bottom,
            clamp_unit(line.red),
            clamp_unit(line.green),
            clamp_unit(line.blue),
          ),
        )
      Adjustment(line) =>
        stack.add(
          @writer.LayerSpec::new_adjustment(
            line.name,
            line.left,
            line.top,
            line.right,
            line.bottom,
            if line.solid {
              @writer.AdjustmentKind::SolidColor(
                clamp_unit(line.red),
                clamp_unit(line.green),
                clamp_unit(line.blue),
              )
            } else {
              @writer.AdjustmentKind::BrightnessContrast(
                line.brightness,
                line.contrast,
              )
            },
          ),
        )
    }
  }
  let header = @header.FileHeader::new(
    if spec.psb {
      2
    } else {
      1
    },
    channels,
    spec.height,
    spec.width,
    spec.depth,
    spec.color_mode,
  )
  let planes : Array[Bytes] = []
  for i in 0..<base {
    let value = if i < spec.background.length() {
      spec.background[i]
    } else {
      0
    }
    planes.push(fill_plane(spec.width, spec.height, value))
  }
  if with_alpha {
    let value = if base < spec.background.length() {
      spec.background[base]
    } else {
      255
    }
    planes.push(fill_plane(spec.width, spec.height, value))
  }
  let document = @writer.Document::new(
    header,
    b"",
    [],
    Some(stack.to_bytes(spec.psb)),
    @writer.raw_image_data(planes),
  )
  Ok(document.to_bytes())
}

///|
/// 生成 `宽 × 高` 的 RGBA 数据。
fn fill_rgba(
  width : Int32,
  height : Int32,
  red : Int32,
  green : Int32,
  blue : Int32,
  alpha : Int32,
) -> Bytes {
  let out = @io.Writer::new()
  let count = if width > 0 && height > 0 { width * height } else { 0 }
  for _ in 0..<count {
    out.write_u8(clamp_byte(red))
    out.write_u8(clamp_byte(green))
    out.write_u8(clamp_byte(blue))
    out.write_u8(clamp_byte(alpha))
  }
  out.to_bytes()
}

///|
/// 生成单通道平面，全部填同一个值。
fn fill_plane(width : Int32, height : Int32, value : Int32) -> Bytes {
  let out = @io.Writer::new()
  let count = if width > 0 && height > 0 { width * height } else { 0 }
  let byte = clamp_byte(value)
  for _ in 0..<count {
    out.write_u8(byte)
  }
  out.to_bytes()
}

///|
/// 夹到 0–255。
fn clamp_byte(value : Int32) -> Int32 {
  if value < 0 {
    0
  } else if value > 255 {
    255
  } else {
    value
  }
}

///|
/// 夹到 0–1。
fn clamp_unit(value : Int32) -> Double {
  clamp_byte(value).to_double() / 255.0
}

///|
/// 按空白切分一行，支持双引号与 `#` 注释。
fn tokenize(line : String) -> Array[String] {
  let out : Array[String] = []
  let chars = line.to_array()
  let mut sb = StringBuilder()
  let mut has_token = false
  let mut in_quote = false
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if in_quote {
      if c == '"' {
        in_quote = false
      } else if c == '\\' && i + 1 < chars.length() {
        i += 1
        sb.write_char(chars[i])
      } else {
        sb.write_char(c)
      }
      has_token = true
    } else if c == '#' {
      break
    } else if c == '"' {
      in_quote = true
      has_token = true
    } else if c == ' ' || c == '\t' || c == '\r' {
      if has_token {
        out.push(sb.to_string())
        sb = StringBuilder()
        has_token = false
      }
    } else {
      sb.write_char(c)
      has_token = true
    }
    i += 1
  }
  if has_token {
    out.push(sb.to_string())
  }
  out
}

///|
/// 取第 `index` 个记号。
fn token_at(tokens : Array[String], index : Int32) -> String? {
  if index < 0 || index >= tokens.length() {
    None
  } else {
    Some(tokens[index])
  }
}

///|
/// 取第 `index` 个整数记号。
fn int_at(tokens : Array[String], index : Int32) -> Int32? {
  match token_at(tokens, index) {
    None => None
    Some(v) => parse_int(v)
  }
}

///|
/// 解析十进制整数。
fn parse_int(text : String) -> Int32? {
  let chars = text.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1
  if chars[0] == '-' {
    sign = -1
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= chars.length() {
    return None
  }
  let mut value = 0
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
    i += 1
  }
  Some(sign * value)
}

///|
/// 解析十进制小数。
fn parse_double(text : String) -> Double? {
  let chars = text.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1.0
  if chars[0] == '-' {
    sign = -1.0
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  let mut value = 0.0
  let mut digits = false
  while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
    value = value * 10.0 + (chars[i].to_int() - '0'.to_int()).to_double()
    i += 1
    digits = true
  }
  if i < chars.length() && chars[i] == '.' {
    i += 1
    let mut scale = 0.1
    while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
      value += (chars[i].to_int() - '0'.to_int()).to_double() * scale
      scale *= 0.1
      i += 1
      digits = true
    }
  }
  if !digits || i != chars.length() {
    None
  } else {
    Some(sign * value)
  }
}

///|
/// 拆分 `key=value`。
fn split_option(token : String) -> (String, String)? {
  let chars = token.to_array()
  for i in 0..<chars.length() {
    if chars[i] == '=' {
      let key = StringBuilder()
      let value = StringBuilder()
      for j in 0..<i {
        key.write_char(chars[j])
      }
      for j in (i + 1)..<chars.length() {
        value.write_char(chars[j])
      }
      return Some((key.to_string(), value.to_string()))
    }
  }
  None
}

///|
/// 按单个字符切分。
fn split_char(text : String, separator : Char) -> Array[String] {
  let out : Array[String] = []
  let sb = StringBuilder()
  for c in text {
    if c == separator {
      out.push(sb.to_string())
      sb.reset()
    } else {
      sb.write_char(c)
    }
  }
  out.push(sb.to_string())
  out
}

///|
/// 构造一条带定位的错误。
fn fail(message : String) -> Result[Bool, @error.PsdError] {
  Err(@error.PsdError::Malformed(message))
}
