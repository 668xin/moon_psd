///|
/// 无损往返校验：`parse → write → parse`。
///
/// 结构与像素分开判定：
/// - **结构**：头部字段、资源块（ID / 名称 / 数据）、图层记录（名字、矩形、
///   混合键、不透明度、标志位、通道表）；
/// - **像素**：逐通道解码后比较原始样本字节，蒙版通道按蒙版矩形解码。
///
/// 只要有一项不相等，`is_ok()` 就是 false，具体差异写进 `mismatches`。

///|
/// 一次往返校验的结果。
pub struct RoundTripReport {
  mut header_equal : Bool
  mut resources_equal : Bool
  mut structure_equal : Bool
  mut pixels_equal : Bool
  mut layer_count : Int32
  mut channels_compared : Int32
  mismatches : Array[String]
}

///|
/// 头部字段是否一致。
pub fn RoundTripReport::header_equal(self : RoundTripReport) -> Bool {
  self.header_equal
}

///|
/// 资源块是否一致。
pub fn RoundTripReport::resources_equal(self : RoundTripReport) -> Bool {
  self.resources_equal
}

///|
/// 图层结构是否一致。
pub fn RoundTripReport::structure_equal(self : RoundTripReport) -> Bool {
  self.structure_equal
}

///|
/// 像素是否一致。
pub fn RoundTripReport::pixels_equal(self : RoundTripReport) -> Bool {
  self.pixels_equal
}

///|
/// 图层记录数（含组标记）。
pub fn RoundTripReport::layer_count(self : RoundTripReport) -> Int32 {
  self.layer_count
}

///|
/// 实际参与比对的通道数。
pub fn RoundTripReport::channels_compared(self : RoundTripReport) -> Int32 {
  self.channels_compared
}

///|
/// 差异描述。
pub fn RoundTripReport::mismatches(self : RoundTripReport) -> Array[String] {
  self.mismatches
}

///|
/// 是否整体一致。
pub fn RoundTripReport::is_ok(self : RoundTripReport) -> Bool {
  self.header_equal &&
  self.resources_equal &&
  self.structure_equal &&
  self.pixels_equal
}

///|
/// 文本报告。
pub fn RoundTripReport::to_text(self : RoundTripReport) -> String {
  let out = StringBuilder()
  out.write_string(
    "头部 \{if self.header_equal { "一致" } else { "不一致" }}  " +
    "资源 \{if self.resources_equal { "一致" } else { "不一致" }}  " +
    "图层结构 \{if self.structure_equal { "一致" } else { "不一致" }}  " +
    "像素 \{if self.pixels_equal { "一致" } else { "不一致" }}\n",
  )
  out.write_string(
    "图层记录 \{self.layer_count} 条，比对通道 \{self.channels_compared} 个",
  )
  for item in self.mismatches {
    out.write_string("\n  - \{item}")
  }
  out.to_string()
}

///|
/// JSON 报告。
pub fn RoundTripReport::to_json(self : RoundTripReport) -> String {
  let out = StringBuilder()
  out.write_string("{\"ok\":")
  out.write_string(if self.is_ok() { "true" } else { "false" })
  out.write_string(",\"header\":")
  out.write_string(if self.header_equal { "true" } else { "false" })
  out.write_string(",\"resources\":")
  out.write_string(if self.resources_equal { "true" } else { "false" })
  out.write_string(",\"structure\":")
  out.write_string(if self.structure_equal { "true" } else { "false" })
  out.write_string(",\"pixels\":")
  out.write_string(if self.pixels_equal { "true" } else { "false" })
  out.write_string(",\"layers\":\{self.layer_count}")
  out.write_string(",\"channels\":\{self.channels_compared}")
  out.write_string(",\"mismatches\":[")
  for i in 0..<self.mismatches.length() {
    if i > 0 {
      out.write_string(",")
    }
    out.write_string("\"\{escape(self.mismatches[i])}\"")
  }
  out.write_string("]}")
  out.to_string()
}

///|
/// 重新序列化整份文件：解析四个分区后按规范重写，未知块原样带回。
///
/// 这是 `verify` 的第一步，也作为 CLI `rewrite` 的实现。
pub fn rewrite(data : Bytes) -> Result[Bytes, @error.PsdError] {
  let header = match @header.FileHeader::parse(data) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let layout = match @header.SectionLayout::parse(data) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let resources = match
    @resource.ImageResources::parse_at(
      layout.image_resources.slice(data),
      layout.image_resources.offset,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let lam : @layer.LayerAndMask? = if layout.layer_and_mask.length > 0 {
    match
      @layer.LayerAndMask::parse(
        layout.layer_and_mask.slice(data),
        header.is_psb(),
        layout.layer_and_mask.offset,
      ) {
      Ok(v) => Some(v)
      Err(e) => return Err(e)
    }
  } else {
    None
  }
  let rewritten_lam = match lam {
    None => None
    Some(value) =>
      match @writer.write_layer_and_mask(value, header.is_psb()) {
        Ok(bytes) => Some(bytes)
        Err(e) => return Err(e)
      }
  }
  let document = @writer.Document::new(
    header,
    layout.color_mode_data.slice(data),
    resources.items(),
    rewritten_lam,
    layout.image_data.slice(data),
  )
  Ok(document.to_bytes())
}

///|
/// 对一份文件执行往返校验。
pub fn verify(data : Bytes) -> Result[RoundTripReport, @error.PsdError] {
  let header = match @header.FileHeader::parse(data) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let layout = match @header.SectionLayout::parse(data) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let resources = match
    @resource.ImageResources::parse_at(
      layout.image_resources.slice(data),
      layout.image_resources.offset,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let lam : @layer.LayerAndMask? = if layout.layer_and_mask.length > 0 {
    match
      @layer.LayerAndMask::parse(
        layout.layer_and_mask.slice(data),
        header.is_psb(),
        layout.layer_and_mask.offset,
      ) {
      Ok(v) => Some(v)
      Err(e) => return Err(e)
    }
  } else {
    None
  }
  let rewritten_lam = match lam {
    None => None
    Some(value) =>
      match @writer.write_layer_and_mask(value, header.is_psb()) {
        Ok(bytes) => Some(bytes)
        Err(e) => return Err(e)
      }
  }
  let document = @writer.Document::new(
    header,
    layout.color_mode_data.slice(data),
    resources.items(),
    rewritten_lam,
    layout.image_data.slice(data),
  )
  let rewritten = document.to_bytes()
  let second = match @header.FileHeader::parse(rewritten) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let report : RoundTripReport = {
    header_equal: true,
    resources_equal: true,
    structure_equal: true,
    pixels_equal: true,
    layer_count: 0,
    channels_compared: 0,
    mismatches: [],
  }
  compare_header(report, header, second)
  let second_resources = match @header.SectionLayout::parse(rewritten) {
    Ok(l2) =>
      match
        @resource.ImageResources::parse_at(
          l2.image_resources.slice(rewritten),
          l2.image_resources.offset,
        ) {
        Ok(r2) => Some(r2)
        Err(_) => None
      }
    Err(_) => None
  }
  match second_resources {
    None => {
      report.resources_equal = false
      report.mismatches.push("重写文件无法解析图像资源")
    }
    Some(value) => compare_resources(report, resources, value)
  }
  match lam {
    None => ()
    Some(left) => {
      let l2 = match @header.SectionLayout::parse(rewritten) {
        Ok(l) => l
        Err(_) => {
          report.structure_equal = false
          report.mismatches.push("重写文件无法解析分区")
          return Ok(report)
        }
      }
      let right = match
        @layer.LayerAndMask::parse(
          l2.layer_and_mask.slice(rewritten),
          header.is_psb(),
          l2.layer_and_mask.offset,
        ) {
        Ok(v) => v
        Err(_) => {
          report.structure_equal = false
          report.pixels_equal = false
          report.mismatches.push("重写文件无法解析图层")
          return Ok(report)
        }
      }
      compare_layers(report, left, right, header)
    }
  }
  Ok(report)
}

///|
/// 比较头部字段。
fn compare_header(
  report : RoundTripReport,
  left : @header.FileHeader,
  right : @header.FileHeader,
) -> Unit {
  if left.version != right.version {
    report.header_equal = false
    report.mismatches.push("header.version")
  }
  if left.channels != right.channels {
    report.header_equal = false
    report.mismatches.push("header.channels")
  }
  if left.width != right.width || left.height != right.height {
    report.header_equal = false
    report.mismatches.push("header.size")
  }
  if left.depth != right.depth {
    report.header_equal = false
    report.mismatches.push("header.depth")
  }
  if left.color_mode != right.color_mode {
    report.header_equal = false
    report.mismatches.push("header.color_mode")
  }
}

///|
/// 比较图像资源块。
fn compare_resources(
  report : RoundTripReport,
  left : @resource.ImageResources,
  right : @resource.ImageResources,
) -> Unit {
  let a = left.items()
  let b = right.items()
  if a.length() != b.length() {
    report.resources_equal = false
    report.mismatches.push("resources.count \{a.length()} != \{b.length()}")
    return
  }
  for i in 0..<a.length() {
    if a[i].id != b[i].id || a[i].name != b[i].name || a[i].data != b[i].data {
      report.resources_equal = false
      report.mismatches.push("resources[\{i}]")
    }
  }
}

///|
/// 比较图层记录与通道像素。
fn compare_layers(
  report : RoundTripReport,
  left : @layer.LayerAndMask,
  right : @layer.LayerAndMask,
  header : @header.FileHeader,
) -> Unit {
  let a = left.layer_info().layers()
  let b = right.layer_info().layers()
  report.layer_count = a.length()
  if a.length() != b.length() {
    report.structure_equal = false
    report.pixels_equal = false
    report.mismatches.push("layers.count \{a.length()} != \{b.length()}")
    return
  }
  for i in 0..<a.length() {
    let l = a[i]
    let r = b[i]
    if l.name() != r.name() {
      report.structure_equal = false
      report.mismatches.push("layers[\{i}].name")
    }
    if l.rect().top() != r.rect().top() ||
      l.rect().left() != r.rect().left() ||
      l.rect().bottom() != r.rect().bottom() ||
      l.rect().right() != r.rect().right() {
      report.structure_equal = false
      report.mismatches.push("layers[\{i}].rect")
    }
    if l.blend_key() != r.blend_key() ||
      l.opacity() != r.opacity() ||
      l.clipping() != r.clipping() ||
      l.flags() != r.flags() {
      report.structure_equal = false
      report.mismatches.push("layers[\{i}].attributes")
    }
    if l.channels().length() != r.channels().length() {
      report.structure_equal = false
      report.pixels_equal = false
      report.mismatches.push("layers[\{i}].channel_count")
      continue
    }
    for j in 0..<l.channels().length() {
      let lc = l.channels()[j]
      let rc = r.channels()[j]
      if lc.id() != rc.id() || lc.data_length() != rc.data_length() {
        report.structure_equal = false
        report.mismatches.push("layers[\{i}].channels[\{j}]")
      }
      let (width, height) = channel_size(l, lc.id())
      let left_data = match left.layer_info().channel_data(lc) {
        None => {
          report.pixels_equal = false
          report.mismatches.push("layers[\{i}].channels[\{j}].missing_left")
          continue
        }
        Some(v) => v
      }
      let right_data = match right.layer_info().channel_data(rc) {
        None => {
          report.pixels_equal = false
          report.mismatches.push("layers[\{i}].channels[\{j}].missing_right")
          continue
        }
        Some(v) => v
      }
      let left_decoded = match
        @channel.ChannelData::decode(
          left_data,
          width,
          height,
          header.depth,
          header.is_psb(),
        ) {
        Err(_) => {
          report.pixels_equal = false
          report.mismatches.push("layers[\{i}].channels[\{j}].decode_left")
          continue
        }
        Ok(v) => v
      }
      let right_decoded = match
        @channel.ChannelData::decode(
          right_data,
          width,
          height,
          header.depth,
          header.is_psb(),
        ) {
        Err(_) => {
          report.pixels_equal = false
          report.mismatches.push("layers[\{i}].channels[\{j}].decode_right")
          continue
        }
        Ok(v) => v
      }
      report.channels_compared += 1
      if left_decoded.bytes() != right_decoded.bytes() {
        report.pixels_equal = false
        report.mismatches.push("layers[\{i}].channels[\{j}].pixels")
      }
    }
  }
}

///|
/// 通道的矩形尺寸：蒙版通道用蒙版矩形，其余用图层矩形。
fn channel_size(record : @layer.LayerRecord, id : Int32) -> (Int32, Int32) {
  let rect = if id == @spec.channel_id_real_mask {
    match record.mask() {
      Some(mask) =>
        match mask.real_rect() {
          Some(value) => value
          None => mask.rect()
        }
      None => record.rect()
    }
  } else if id == @spec.channel_id_user_mask {
    match record.mask() {
      Some(mask) => mask.rect()
      None => record.rect()
    }
  } else {
    record.rect()
  }
  (rect.width(), rect.height())
}

///|
/// JSON 字符串转义。
fn escape(value : String) -> String {
  let out = StringBuilder()
  for c in value {
    if c == '"' {
      out.write_string("\\\"")
    } else if c == '\\' {
      out.write_string("\\\\")
    } else if c == '\n' {
      out.write_string("\\n")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}
