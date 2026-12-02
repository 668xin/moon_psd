///|
/// 文件中一段连续字节的位置与长度。
///
/// 偏移与长度都用 `Int64`：PSB 允许 300000 × 300000 的画布，
/// 单是未压缩的通道数据就可能超过 `Int32` 上限（4 GiB）。
/// 用 `Int32` 存会在超大文件上静默回绕成负数，那是最难查的一类 bug。
pub struct Span {
  offset : Int64
  length : Int64
}

///|
/// 构造一段区间。
pub fn Span::new(offset : Int64, length : Int64) -> Span {
  { offset, length, }
}

///|
/// 区间结束位置（不含）。
pub fn Span::end(self : Span) -> Int64 {
  self.offset + self.length
}

///|
/// 长度是否为 0。
pub fn Span::is_empty(self : Span) -> Bool {
  self.length <= 0
}

///|
/// 按区间取出对应的字节（复制一份独立 `Bytes`）。
///
/// 区间超出数据范围时**截断**而不是失败：调用方通常刚用同一份数据
/// 生成过这个区间，越界意味着文件被截断，此时返回能读到的部分
/// 比直接报错更有助于诊断（上层 `validate` 会单独检查完整性）。
pub fn Span::slice(self : Span, data : Bytes) -> Bytes {
  let total = data.length().to_int64()
  let start = if self.offset < 0 {
    0L
  } else if self.offset > total {
    total
  } else {
    self.offset
  }
  let raw_end = start + self.length
  let end = if raw_end > total { total } else { raw_end }
  if end <= start {
    return b""
  }
  data[start.to_int():end.to_int()].to_owned()
}

///|
/// 手写 Show：`[offset, offset+length)`。
pub impl Show for Span with fn output(self, logger) {
  logger.write_string("[\{self.offset}, \{self.end()})")
}

///|
/// 四个顺序分区在文件中的布局。
///
/// 规范里的顺序是固定的：文件头 → Color Mode Data → Image Resources →
/// Layer and Mask Information → Image Data。前三个分区各自带长度字段，
/// 因此它们的偏移只能靠**顺序累加**得到，没有独立的索引表可查。
///
/// 长度字段的宽度有一处版本差异：Layer and Mask 在 PSD 下是 4 字节，
/// 在 PSB 下是 8 字节。实测把 PSB 的当 4 字节读会得到 0，
/// 看起来像「空分区」，非常容易误判。
pub struct SectionLayout {
  /// 文件总长度，用于校验最后一个分区。
  file_size : Int64
  color_mode_data : Span
  image_resources : Span
  layer_and_mask : Span
  /// Image Data 没有长度字段，从当前位置一直延伸到文件末尾。
  image_data : Span
}

///|
/// 解析文件头与四个分区的长度字段。
///
/// 只读长度、不读内容，所以对超大文件也是常数级开销——
/// 这是「按需解压、不整文件驻留」这条设计约束的入口。
pub fn SectionLayout::parse(
  data : Bytes,
) -> Result[SectionLayout, @error.PsdError] {
  let header = match FileHeader::parse(data) {
    Err(e) => return Err(e)
    Ok(h) => h
  }
  let total = data.length().to_int64()
  let cur = @io.Reader::new(data)
  if !cur.skip(@spec.header_size) {
    return Err(eof_at(cur, @spec.header_size))
  }
  let cm_len = match read_length(cur, 4) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let color_mode_data = match
    take_section(cur, @spec.section_color_mode, cm_len, total) {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  let ir_len = match read_length(cur, 4) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let image_resources = match
    take_section(cur, @spec.section_image_resources, ir_len, total) {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  // 版本差异：PSB 的 Layer and Mask 长度字段是 8 字节。
  let lm_width = if header.is_psb() { 8 } else { 4 }
  let lm_len = match read_length(cur, lm_width) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let layer_and_mask = match
    take_section(cur, @spec.section_layer_and_mask, lm_len, total) {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  let image_offset = cur.position().to_int64()
  Ok({
    file_size: total,
    color_mode_data,
    image_resources,
    layer_and_mask,
    image_data: Span::new(image_offset, total - image_offset),
  })
}

///|
/// 偏移 26 之后的四个分区长度之和是否正好覆盖到文件末尾。
///
/// 正常情况下恒为 `true`；返回 `false` 说明分区长度字段被改过，
/// 或者文件被追加/截断过。写盘后校验会用到。
pub fn SectionLayout::is_consistent(self : SectionLayout) -> Bool {
  self.image_data.end() == self.file_size
}

///|
/// 三个带长度字段的分区 + 文件头，一共占了多少字节。
pub fn SectionLayout::declared_prefix_size(self : SectionLayout) -> Int64 {
  self.image_data.offset
}

///|
/// 读一个分区长度字段。`width` 只能是 4 或 8。
fn read_length(
  cur : @io.Reader,
  width : Int32,
) -> Result[Int64, @error.PsdError] {
  let raw = if width == 8 { cur.read_u64_be() } else { cur.read_u32_be() }
  match raw {
    None => Err(eof_at(cur, width))
    Some(v) => Ok(v)
  }
}

///|
/// 校验长度并跳过该分区，返回它的区间。
///
/// 长度校验用 `len > total - offset` 而不是 `offset + len > total`：
/// 后者在 `len` 接近 `Int64` 上限时会先溢出成负数，反而判定为「没超」。
fn take_section(
  cur : @io.Reader,
  name : String,
  len : Int64,
  total : Int64,
) -> Result[Span, @error.PsdError] {
  let offset = cur.position().to_int64()
  let available = total - offset
  if len < 0 || len > available {
    return Err(@error.PsdError::TruncatedSection(name, len, available))
  }
  if !cur.skip(len.to_int()) {
    return Err(@error.PsdError::TruncatedSection(name, len, available))
  }
  Ok(Span::new(offset, len))
}
