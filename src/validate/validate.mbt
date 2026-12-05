///|
/// 校验器：把「能打开」升级为「能信任」。
///
/// 解析器的原则是尽量不抛错（未知块原样保留），校验器则相反：
/// 只读不修，把所有可疑点按 error / warning / info 分级列出来，
/// 每条都带字段名与文件偏移，方便定位。
///
/// 校验不依赖解析成功：文件头坏掉时只报头部问题；
/// 分区坏掉时只报到该分区，后面的规则不再硬套。

///|
/// 诊断级别。
#derive(Debug, Eq)
pub(all) enum Severity {
  Error
  Warning
  Info
}

///|
/// 一条诊断。
pub struct Diagnostic {
  severity : Severity
  code : String
  field : String
  offset : Int64
  message : String
}

///|
/// 校验或差分报告。
pub struct Report {
  diagnostics : Array[Diagnostic]
}

///|
/// 一条字段差异。
pub struct Difference {
  field : String
  left : String
  right : String
}

///|
/// 级别文本。
pub fn Severity::label(self : Severity) -> String {
  match self {
    Error => "error"
    Warning => "warning"
    Info => "info"
  }
}

///|
/// 字段名。
pub fn Diagnostic::field(self : Diagnostic) -> String {
  self.field
}

///|
/// 消息。
pub fn Diagnostic::message(self : Diagnostic) -> String {
  self.message
}

///|
/// 诊断级别。
pub fn Diagnostic::severity(self : Diagnostic) -> Severity {
  self.severity
}

///|
/// 文件偏移。
pub fn Diagnostic::offset(self : Diagnostic) -> Int64 {
  self.offset
}

///|
/// 全部诊断。
pub fn Report::diagnostics(self : Report) -> Array[Diagnostic] {
  self.diagnostics
}

///|
/// error 数量。
pub fn Report::error_count(self : Report) -> Int32 {
  count_of(self, Error)
}

///|
/// warning 数量。
pub fn Report::warning_count(self : Report) -> Int32 {
  count_of(self, Warning)
}

///|
/// info 数量。
pub fn Report::info_count(self : Report) -> Int32 {
  count_of(self, Info)
}

///|
/// 是否存在 error。
pub fn Report::has_errors(self : Report) -> Bool {
  self.error_count() > 0
}

///|
/// 是否没有任何问题。
pub fn Report::is_clean(self : Report) -> Bool {
  self.diagnostics.length() == 0
}

///|
/// 文本报告：每条一行，末尾给汇总。
pub fn Report::to_text(self : Report) -> String {
  let out = StringBuilder()
  for item in self.diagnostics {
    out.write_string(
      "[\{item.severity.label()}] \{item.field} @ \{item.offset} (\{item.code}): \{item.message}\n",
    )
  }
  out.write_string(
    "共 \{self.diagnostics.length()} 条：error \{self.error_count()}，" +
    "warning \{self.warning_count()}，info \{self.info_count()}",
  )
  out.to_string()
}

///|
/// JSON 报告，便于脚本消费。
pub fn Report::to_json(self : Report) -> String {
  let out = StringBuilder()
  out.write_string("{\"diagnostics\":[")
  for i in 0..<self.diagnostics.length() {
    if i > 0 {
      out.write_string(",")
    }
    let item = self.diagnostics[i]
    out.write_string("{\"severity\":\"\{item.severity.label()}\",")
    out.write_string("\"field\":\"\{escape_json(item.field)}\",")
    out.write_string("\"offset\":\{item.offset},")
    out.write_string("\"message\":\"\{escape_json(item.message)}\"}")
  }
  out.write_string("],\"errors\":\{self.error_count()},")
  out.write_string("\"warnings\":\{self.warning_count()},")
  out.write_string("\"infos\":\{self.info_count()}}")
  out.to_string()
}

///|
/// 校验整份文件。
pub fn validate(data : Bytes) -> Report {
  let report : Report = { diagnostics: [], }
  let header = match @header.FileHeader::parse(data) {
    Err(e) => {
      add(report, Error, "header/parse", "header", 0L, "\{e}")
      return report
    }
    Ok(h) => h
  }
  check_header(report, header)
  let layout = match @header.SectionLayout::parse(data) {
    Err(e) => {
      add(report, Error, "sections/parse", "sections", 0L, "\{e}")
      return report
    }
    Ok(l) => l
  }
  if !layout.is_consistent() {
    add(
      report,
      Error,
      "sections/overlap",
      "sections",
      layout.layer_and_mask.offset,
      "分区长度之和超过文件大小",
    )
  }
  check_color_mode(report, header, layout)
  check_resources(report, data, layout)
  check_layers(report, header, data, layout)
  check_image_data(report, header, data, layout)
  report
}

///|
/// 比较两份文件的结构差异（文件头 + 分区 + 资源 + 图层摘要）。
///
/// 不做像素比对：像素属于合成阶段，差分报告只回答「结构哪里不同」。
pub fn diff_documents(left : Bytes, right : Bytes) -> Array[Difference] {
  let out : Array[Difference] = []
  let left_header = @header.FileHeader::parse(left)
  let right_header = @header.FileHeader::parse(right)
  push_diff(
    out,
    "header.width",
    header_field(left_header, "width"),
    header_field(right_header, "width"),
  )
  push_diff(
    out,
    "header.height",
    header_field(left_header, "height"),
    header_field(right_header, "height"),
  )
  push_diff(
    out,
    "header.channels",
    header_field(left_header, "channels"),
    header_field(right_header, "channels"),
  )
  push_diff(
    out,
    "header.depth",
    header_field(left_header, "depth"),
    header_field(right_header, "depth"),
  )
  push_diff(
    out,
    "header.color_mode",
    header_field(left_header, "color_mode"),
    header_field(right_header, "color_mode"),
  )
  let left_layout = @header.SectionLayout::parse(left)
  let right_layout = @header.SectionLayout::parse(right)
  push_diff(
    out,
    "section.layer_and_mask",
    layout_field(left_layout, "layer"),
    layout_field(right_layout, "layer"),
  )
  push_diff(
    out,
    "section.image_data",
    layout_field(left_layout, "image"),
    layout_field(right_layout, "image"),
  )
  push_diff(out, "resources", resource_ids(left), resource_ids(right))
  let left_layers = layer_names(left)
  let right_layers = layer_names(right)
  push_diff(
    out,
    "layers",
    "\{left_layers.length()}",
    "\{right_layers.length()}",
  )
  for i in 0..<max_int(left_layers.length(), right_layers.length()) {
    let l = if i < left_layers.length() { left_layers[i] } else { "<无>" }
    let r = if i < right_layers.length() { right_layers[i] } else { "<无>" }
    push_diff(out, "layers[\{i}]", l, r)
  }
  out
}

///|
/// 差分 Markdown 报告。
pub fn diff_markdown(
  left_path : String,
  right_path : String,
  diffs : Array[Difference],
) -> String {
  let out = StringBuilder()
  out.write_string("# PSD 差分报告\n\n")
  out.write_string("- 左：\{left_path}\n")
  out.write_string("- 右：\{right_path}\n")
  out.write_string("- 差异：\{diffs.length()} 项\n\n")
  if diffs.length() == 0 {
    out.write_string("两份文件结构一致。\n")
    return out.to_string()
  }
  out.write_string("| 字段 | 左 | 右 |\n|---|---|---|\n")
  for item in diffs {
    out.write_string(
      "| \{item.field} | \{cell(item.left)} | \{cell(item.right)} |\n",
    )
  }
  out.to_string()
}

///|
fn add(
  report : Report,
  severity : Severity,
  code : String,
  field : String,
  offset : Int64,
  message : String,
) -> Unit {
  report.diagnostics.push({ severity, code, field, offset, message, })
}

///|
fn count_of(report : Report, severity : Severity) -> Int32 {
  let mut count = 0
  for item in report.diagnostics {
    if item.severity == severity {
      count += 1
    }
  }
  count
}

///|
fn check_header(report : Report, header : @header.FileHeader) -> Unit {
  if header.width <= 0 || header.height <= 0 {
    add(
      report,
      Error,
      "header/dimensions",
      "header",
      0L,
      "画布尺寸必须为正",
    )
  }
  if !header.is_psb() && (header.width > 30_000 || header.height > 30_000) {
    add(
      report,
      Error,
      "header/dimensions",
      "header",
      0L,
      "PSD 画布上限为 30000",
    )
  }
  if header.width > 300_000 || header.height > 300_000 {
    add(
      report,
      Error,
      "header/dimensions",
      "header",
      0L,
      "画布尺寸超出 PSB 上限",
    )
  }
  if header.channels < 1 || header.channels > 56 {
    add(
      report,
      Error,
      "header/channels",
      "header",
      12L,
      "通道数超出 1–56",
    )
  }
  if header.channels > 24 {
    add(
      report,
      Warning,
      "header/channels",
      "header",
      12L,
      "通道数偏多，可能损坏",
    )
  }
}

///|
fn check_color_mode(
  report : Report,
  header : @header.FileHeader,
  layout : @header.SectionLayout,
) -> Unit {
  let length = layout.color_mode_data.length
  let expects_data = header.color_mode == @spec.ColorMode::Indexed ||
    header.color_mode == @spec.ColorMode::Duotone
  if expects_data && length == 0 {
    add(
      report,
      Warning,
      "color_mode/empty",
      "color_mode_data",
      layout.color_mode_data.offset,
      "索引色/双色调模式没有调色板数据",
    )
  }
  if !expects_data && length > 0 {
    add(
      report,
      Warning,
      "color_mode/unexpected",
      "color_mode_data",
      layout.color_mode_data.offset,
      "非索引色/双色调模式出现色彩模式数据",
    )
  }
}

///|
fn check_resources(
  report : Report,
  data : Bytes,
  layout : @header.SectionLayout,
) -> Unit {
  let parsed = @resource.ImageResources::parse_at(
    layout.image_resources.slice(data),
    layout.image_resources.offset,
  )
  let resources = match parsed {
    Err(e) => {
      add(
        report,
        Error,
        "resources/parse",
        "image_resources",
        layout.image_resources.offset,
        "\{e}",
      )
      return
    }
    Ok(r) => r
  }
  if !resources.trailing.is_empty() {
    add(
      report,
      Warning,
      "resources/trailing",
      "image_resources",
      layout.image_resources.offset +
      layout.image_resources.length -
      resources.trailing.length().to_int64(),
      "资源分区末尾有 \{resources.trailing.length()} 字节未解析",
    )
  }
  let seen : Array[Int32] = []
  for item in resources.items() {
    if item.id == 0 {
      add(
        report,
        Warning,
        "resources/id",
        "image_resources",
        0L,
        "资源 ID 为 0",
      )
    }
    if seen.contains(item.id) {
      add(
        report,
        Warning,
        "resources/duplicate",
        "image_resources",
        0,
        "资源 ID \{item.id} 重复",
      )
    }
    seen.push(item.id)
  }
  if layout.image_resources.length > 0 && !seen.contains(1005) {
    add(
      report,
      Info,
      "resources/resolution",
      "image_resources",
      layout.image_resources.offset,
      "缺少分辨率资源块（1005）",
    )
  }
}

///|
fn check_layers(
  report : Report,
  header : @header.FileHeader,
  data : Bytes,
  layout : @header.SectionLayout,
) -> Unit {
  if layout.layer_and_mask.length == 0 {
    add(
      report,
      Info,
      "layers/absent",
      "layer_and_mask",
      layout.layer_and_mask.offset,
      "没有图层分区",
    )
    return
  }
  let parsed = @layer.LayerAndMask::parse(
    layout.layer_and_mask.slice(data),
    header.is_psb(),
    layout.layer_and_mask.offset,
  )
  let lam = match parsed {
    Err(e) => {
      add(
        report,
        Error,
        "layers/parse",
        "layer_and_mask",
        layout.layer_and_mask.offset,
        "\{e}",
      )
      return
    }
    Ok(v) => v
  }
  let info = lam.layer_info()
  let layers = info.layers()
  if abs_int(info.raw_layer_count()) != layers.length() {
    add(
      report,
      Error,
      "layers/count",
      "layer_and_mask",
      layout.layer_and_mask.offset,
      "图层计数 \{info.raw_layer_count()} 与实际 \{layers.length()} 条记录不符",
    )
  }
  let trailing = info.trailing()
  // Layer Info 按 4 字节对齐，末尾 1–3 个零字节是规范允许的填充，不算残余。
  let mut padding = trailing.length() > 0 && trailing.length() < 4
  if padding {
    for i in 0..<trailing.length() {
      if trailing[i] != b'\x00' {
        padding = false
      }
    }
  }
  if trailing.length() > 0 && !padding {
    add(
      report,
      Warning,
      "layers/trailing",
      "layer_info",
      layout.layer_and_mask.offset,
      "Layer Info 末尾有 \{trailing.length()} 字节未解析",
    )
  }
  let mut depth = 0
  for i in 0..<layers.length() {
    let record = layers[i]
    let field = "layers[\{i}]"
    let rect = record.rect()
    if rect.width() < 0 || rect.height() < 0 {
      // 空图层会用负尺寸占位（如 0×-1），通道里只有 2 字节压缩方式。
      let mut has_pixels = false
      for channel in record.channels() {
        // 负 ID 是透明/蒙版通道，不算图层像素。
        if channel.id() >= 0 && channel.data_length() > 2 {
          has_pixels = true
        }
      }
      if has_pixels {
        add(report, Error, "layer/rect", field, 0L, "图层矩形宽高为负")
      } else {
        add(
          report,
          Info,
          "layer/rect",
          field,
          0L,
          "空图层使用负尺寸占位",
        )
      }
    } else if rect.width() == 0 || rect.height() == 0 {
      let mut has_pixels = false
      for channel in record.channels() {
        // 负 ID 是透明/蒙版通道，不算图层像素。
        if channel.id() >= 0 && channel.data_length() > 2 {
          has_pixels = true
        }
      }
      if has_pixels {
        add(
          report,
          Warning,
          "layer/rect",
          field,
          0L,
          "空矩形但带通道数据",
        )
      }
    } else if rect.top() < 0 ||
      rect.left() < 0 ||
      rect.bottom() > header.height ||
      rect.right() > header.width {
      add(
        report,
        Info,
        "layer/outside_canvas",
        field,
        0,
        "图层矩形超出画布（PSD 允许超出，仅提示）",
      )
    }
    if record.display_name().length() == 0 {
      add(report, Info, "layer/name", field, 0L, "图层名为空")
    }
    if !@spec.BlendMode::is_valid_key(record.blend_key()) {
      add(
        report,
        Warning,
        "layer/blend_key",
        field,
        0,
        "未知混合模式键 \{record.blend_key()}",
      )
    }
    let ids : Array[Int32] = []
    let mut has_alpha = false
    for channel in record.channels() {
      if ids.contains(channel.id()) {
        add(
          report,
          Error,
          "layer/channel_duplicate",
          field,
          0L,
          "通道 ID \{channel.id()} 重复",
        )
      }
      ids.push(channel.id())
      if channel.id() == -1 {
        has_alpha = true
      }
      match info.channel_data(channel) {
        None =>
          add(
            report,
            Error,
            "layer/channel_data",
            field,
            0,
            "通道 \{channel.id()} 数据越界",
          )
        Some(_) => ()
      }
    }
    if !has_alpha && record.channels().length() > 0 {
      add(report, Info, "layer/alpha", field, 0L, "缺少 -1 透明通道")
    }
    if record.extra_trailing().length() > 0 {
      add(
        report,
        Warning,
        "layer/extra_trailing",
        field,
        0,
        "附加数据末尾有 \{record.extra_trailing().length()} 字节未解析",
      )
    }
    match record.section_divider() {
      // 文件自下而上：类型 3 是组边界（开始），1 / 2 是组头（结束）。
      Some(3) => depth += 1
      Some(1) | Some(2) =>
        if depth == 0 {
          add(
            report,
            Error,
            "layer/section_divider",
            field,
            0L,
            "组头没有对应的边界标记",
          )
        } else {
          depth -= 1
        }
      _ => ()
    }
  }
  if depth != 0 {
    add(
      report,
      Error,
      "layer/section_divider",
      "layer_info",
      0,
      "有 \{depth} 个图层组未闭合",
    )
  }
}

///|
fn check_image_data(
  report : Report,
  header : @header.FileHeader,
  data : Bytes,
  layout : @header.SectionLayout,
) -> Unit {
  let body = layout.image_data.slice(data)
  let offset = layout.image_data.offset
  if body.length() == 0 {
    add(
      report,
      Warning,
      "image_data/absent",
      "image_data",
      offset,
      "没有合并图像数据",
    )
    return
  }
  if body.length() < 2 {
    add(
      report,
      Error,
      "image_data/short",
      "image_data",
      offset,
      "图像数据不足 2 字节",
    )
    return
  }
  let cur = @io.Reader::new(body)
  let compression = match cur.read_u16_be() {
    None => 0
    Some(v) => v
  }
  if compression == 0 {
    let row = @channel.row_bytes(header.width, header.depth)
    let expected = header.channels.to_int64() *
      header.height.to_int64() *
      row.to_int64()
    let actual = (body.length() - 2).to_int64()
    if actual < expected {
      add(
        report,
        Error,
        "image_data/length",
        "image_data",
        offset,
        "Raw 图像数据 \{actual} 字节，少于应有的 \{expected} 字节",
      )
    } else if actual > expected {
      add(
        report,
        Warning,
        "image_data/trailing",
        "image_data",
        offset,
        "Raw 图像数据多出 \{actual - expected} 字节",
      )
    }
  } else if compression > 3 {
    add(
      report,
      Error,
      "image_data/compression",
      "image_data",
      offset,
      "未知压缩方式 \{compression}",
    )
  }
}

///|
fn header_field(
  value : Result[@header.FileHeader, @error.PsdError],
  name : String,
) -> String {
  match value {
    Err(_) => "<解析失败>"
    Ok(h) =>
      match name {
        "width" => "\{h.width}"
        "height" => "\{h.height}"
        "channels" => "\{h.channels}"
        "depth" => "\{h.depth}"
        "color_mode" => "\{h.color_mode}"
        _ => "?"
      }
  }
}

///|
fn layout_field(
  value : Result[@header.SectionLayout, @error.PsdError],
  name : String,
) -> String {
  match value {
    Err(_) => "<解析失败>"
    Ok(l) =>
      match name {
        "layer" => "\{l.layer_and_mask.length}"
        "image" => "\{l.image_data.length}"
        _ => "?"
      }
  }
}

///|
fn resource_ids(data : Bytes) -> String {
  let layout = match @header.SectionLayout::parse(data) {
    Err(_) => return "<解析失败>"
    Ok(l) => l
  }
  let items = match
    @resource.ImageResources::parse_at(
      layout.image_resources.slice(data),
      layout.image_resources.offset,
    ) {
    Err(_) => return "<解析失败>"
    Ok(r) => r
  }
  let out = StringBuilder()
  for i in 0..<items.items().length() {
    if i > 0 {
      out.write_string(",")
    }
    out.write_string("\{items.items()[i].id}")
  }
  out.to_string()
}

///|
fn layer_names(data : Bytes) -> Array[String] {
  let out : Array[String] = []
  let header = match @header.FileHeader::parse(data) {
    Err(_) => return out
    Ok(h) => h
  }
  let layout = match @header.SectionLayout::parse(data) {
    Err(_) => return out
    Ok(l) => l
  }
  if layout.layer_and_mask.length == 0 {
    return out
  }
  let lam = match
    @layer.LayerAndMask::parse(
      layout.layer_and_mask.slice(data),
      header.is_psb(),
      layout.layer_and_mask.offset,
    ) {
    Err(_) => return out
    Ok(v) => v
  }
  for record in lam.layer_info().layers() {
    let rect = record.rect()
    out.push(
      "\{record.display_name()}[\{rect.width()}×\{rect.height()},\{record.channels().length()}ch]",
    )
  }
  out
}

///|
/// 字段名。
pub fn Difference::field(self : Difference) -> String {
  self.field
}

///|
/// 左侧值。
pub fn Difference::left(self : Difference) -> String {
  self.left
}

///|
/// 右侧值。
pub fn Difference::right(self : Difference) -> String {
  self.right
}

///|
fn push_diff(
  out : Array[Difference],
  field : String,
  left : String,
  right : String,
) -> Unit {
  if left != right {
    out.push({ field, left, right, })
  }
}

///|
fn max_int(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn abs_int(v : Int32) -> Int32 {
  if v < 0 {
    -v.to_int()
  } else {
    v.to_int()
  }
}

///|
fn cell(value : String) -> String {
  let out = StringBuilder()
  for c in value {
    if c == '|' {
      out.write_string("\\|")
    } else if c == '\n' {
      out.write_string(" ")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
fn escape_json(value : String) -> String {
  let out = StringBuilder()
  for c in value {
    if c == '"' {
      out.write_string("\\\"")
    } else if c == '\\' {
      out.write_string("\\\\")
    } else if c == '\n' {
      out.write_string("\\n")
    } else if c == '\r' {
      out.write_string("\\r")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}
