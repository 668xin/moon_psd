///|
/// 图层记录（Layer Record）。
///
/// 一条记录描述一个图层或一个图层组标记，结构按规范顺序排列：
///
/// ```text
/// 矩形(16) | 通道数(2) | 通道信息表 | 混合签名(4) | 混合模式(4)
/// | 不透明度(1) | 剪贴标志(1) | 标志位(1) | 填充(1) | 附加数据长度(4)
/// | 蒙版数据 | 混合范围 | 图层名（Pascal，4 字节对齐） | 附加信息块
/// ```
///
/// 注意矩形与通道长度都是**有符号**语义：矩形可以为负；通道长度在 PSB 下
/// 是 8 字节，且包含 2 字节压缩方式。
pub struct LayerRecord {
  rect : LayerRect
  channels : Array[LayerChannel]
  blend_signature : Bytes
  blend_key : String
  opacity : Int32
  clipping : Int32
  flags : Int32
  filler : Int32
  mask_data : Bytes
  blending_ranges : Bytes
  name : String
  tagged_blocks : Array[TaggedBlock]
  extra_trailing : Bytes
}

///|
/// 一条通道信息。
///
/// `data_length` 是通道数据总长度（含 2 字节压缩方式）；`data_offset`
/// 在全部图层记录读完后由 `LayerInfo` 回填，指向通道数据的起始位置。
pub struct LayerChannel {
  id : Int32
  data_length : Int64
  mut data_offset : Int64
}

///|
/// 构造一条通道信息。初始偏移为 -1，表示尚未定位。
pub fn LayerChannel::new(id : Int32, data_length : Int64) -> LayerChannel {
  { id, data_length, data_offset: -1L, }
}

///|
/// 通道 ID。0/1/2 为彩色通道，-1 为透明，-2 为用户蒙版，-3 为真实蒙版。
pub fn LayerChannel::id(self : LayerChannel) -> Int32 {
  self.id
}

///|
/// 通道数据的字节数（含压缩方式字段）。
pub fn LayerChannel::data_length(self : LayerChannel) -> Int64 {
  self.data_length
}

///|
/// 通道数据在所属 Layer Info 数据内的偏移。未回填时为 -1。
pub fn LayerChannel::data_offset(self : LayerChannel) -> Int64 {
  self.data_offset
}

///|
/// 回填通道数据偏移。
pub fn LayerChannel::set_data_offset(
  self : LayerChannel,
  offset : Int64,
) -> Unit {
  self.data_offset = offset
}

///|
/// 通道的可读名。
pub fn LayerChannel::label(self : LayerChannel) -> String {
  if self.id == @spec.channel_id_red {
    "Red"
  } else if self.id == @spec.channel_id_green {
    "Green"
  } else if self.id == @spec.channel_id_blue {
    "Blue"
  } else if self.id == @spec.channel_id_transparency {
    "Transparency"
  } else if self.id == @spec.channel_id_user_mask {
    "UserMask"
  } else if self.id == @spec.channel_id_real_mask {
    "RealMask"
  } else {
    "Channel \{self.id}"
  }
}

///|
/// 手写 Show：`Red (123 byte(s))`。
pub impl Show for LayerChannel with fn output(self, logger) {
  logger.write_string("\{self.label()} (\{self.data_length} byte(s))")
}

///|
/// 图层边界矩形。
pub fn LayerRecord::rect(self : LayerRecord) -> LayerRect {
  self.rect
}

///|
/// 通道信息表，顺序与通道数据顺序一致。
pub fn LayerRecord::channels(self : LayerRecord) -> Array[LayerChannel] {
  self.channels
}

///|
/// 通道数。
pub fn LayerRecord::channel_count(self : LayerRecord) -> Int32 {
  self.channels.length()
}

///|
/// 混合模式签名，正常为 `8BIM`。
pub fn LayerRecord::blend_signature(self : LayerRecord) -> Bytes {
  self.blend_signature
}

///|
/// 4 字符混合模式键。注意尾部空格是键的一部分（如 `mul `）。
pub fn LayerRecord::blend_key(self : LayerRecord) -> String {
  self.blend_key
}

///|
/// 不透明度，0–255。
pub fn LayerRecord::opacity(self : LayerRecord) -> Int32 {
  self.opacity
}

///|
/// 剪贴标志：非 0 表示该图层剪贴到下方图层。
pub fn LayerRecord::clipping(self : LayerRecord) -> Int32 {
  self.clipping
}

///|
/// 是否剪贴图层。
pub fn LayerRecord::is_clipping(self : LayerRecord) -> Bool {
  self.clipping != 0
}

///|
/// 原始标志位。
pub fn LayerRecord::flags(self : LayerRecord) -> Int32 {
  self.flags
}

///|
/// 填充字节，规范要求为 0。
pub fn LayerRecord::filler(self : LayerRecord) -> Int32 {
  self.filler
}

///|
/// 是否可见。标志位 bit 1 置位表示**隐藏**。
pub fn LayerRecord::is_visible(self : LayerRecord) -> Bool {
  (self.flags & 0x02) == 0
}

///|
/// 是否保护透明像素（bit 0）。
pub fn LayerRecord::is_transparency_protected(self : LayerRecord) -> Bool {
  (self.flags & 0x01) != 0
}

///|
/// 像素数据是否与图层内容无关（bit 4，调整层/文字层常见）。
pub fn LayerRecord::is_pixel_data_irrelevant(self : LayerRecord) -> Bool {
  (self.flags & 0x10) != 0
}

///|
/// 旧式图层名（Pascal 字符串，Latin-1）。
pub fn LayerRecord::name(self : LayerRecord) -> String {
  self.name
}

///|
/// 优先返回 `luni` 的 Unicode 名，缺失时回退到旧式名。
pub fn LayerRecord::display_name(self : LayerRecord) -> String {
  match self.unicode_name() {
    Some(name) => name
    None => self.name
  }
}

///|
/// `luni` 里的 Unicode 名。没有该块或结构非法时返回 `None`。
pub fn LayerRecord::unicode_name(self : LayerRecord) -> String? {
  match self.find_tag(@spec.tag_unicode_name) {
    Some(block) => block.as_unicode_string()
    None => None
  }
}

///|
/// 图层蒙版数据原样字节。S4 再解析内部结构。
pub fn LayerRecord::mask_data(self : LayerRecord) -> Bytes {
  self.mask_data
}

///|
/// 是否带图层蒙版。
pub fn LayerRecord::has_mask(self : LayerRecord) -> Bool {
  self.mask_data.length() > 0
}

///|
/// 混合范围原样字节。
pub fn LayerRecord::blending_ranges(self : LayerRecord) -> Bytes {
  self.blending_ranges
}

///|
/// 附加信息块。
pub fn LayerRecord::tagged_blocks(self : LayerRecord) -> Array[TaggedBlock] {
  self.tagged_blocks
}

///|
/// 附加数据末尾未解析的残余字节。
pub fn LayerRecord::extra_trailing(self : LayerRecord) -> Bytes {
  self.extra_trailing
}

///|
/// 按 tag 找附加信息块。
pub fn LayerRecord::find_tag(self : LayerRecord, key : String) -> TaggedBlock? {
  for block in self.tagged_blocks {
    if block.key() == key {
      return Some(block)
    }
  }
  None
}

///|
/// `lsct` 分区类型。没有 `lsct` 或取值非法时返回 `None`。
pub fn LayerRecord::section_divider(self : LayerRecord) -> Int32? {
  match self.find_tag(@spec.tag_section_divider) {
    Some(block) => block.section_divider()
    None => None
  }
}

///|
/// 是否为图层组标记（开始或结束）。
pub fn LayerRecord::is_group_marker(self : LayerRecord) -> Bool {
  match self.section_divider() {
    Some(kind) =>
      kind == @spec.section_divider_open_folder ||
      kind == @spec.section_divider_closed_folder ||
      kind == @spec.section_divider_bounding
    None => false
  }
}

///|
/// `lyid` 图层 ID。缺失时返回 `None`。
pub fn LayerRecord::layer_id(self : LayerRecord) -> Int32? {
  match self.find_tag(@spec.tag_layer_id) {
    Some(block) => block.as_u32()
    None => None
  }
}

///|
/// 一行摘要：名字、矩形、可见性、通道数。
pub fn LayerRecord::describe(self : LayerRecord) -> String {
  let visibility = if self.is_visible() { "visible" } else { "hidden" }
  "\{self.display_name()}  \{self.rect.describe()}  \{visibility}  \{self.channel_count()} channel(s)"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for LayerRecord with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 解析一条图层记录。解析器位置从矩形开始，结束时停在附加数据末尾。
fn parse_layer_record(
  cur : @io.Reader,
  is_psb : Bool,
  base_offset : Int64,
) -> Result[LayerRecord, @error.PsdError] {
  let rect = match parse_rect(cur) {
    None => return Err(eof_at(cur, base_offset, 16))
    Some(r) => r
  }
  let channel_count = match cur.read_u16_be() {
    None => return Err(eof_at(cur, base_offset, 2))
    Some(v) => v
  }
  let channels : Array[LayerChannel] = []
  let channel_width = if is_psb { 8 } else { 4 }
  for _ in 0..<channel_count {
    let id = match cur.read_i16_be() {
      None => return Err(eof_at(cur, base_offset, 2))
      Some(v) => v
    }
    let len = match read_length_value(cur, channel_width) {
      None => return Err(eof_at(cur, base_offset, channel_width))
      Some(v) => v
    }
    if len < 0 {
      return Err(@error.PsdError::InvalidValue("channel data length", len))
    }
    channels.push(LayerChannel::new(id, len))
  }
  let blend_offset = base_offset + cur.position().to_int64()
  let blend_signature = match cur.read_bytes(4) {
    None => return Err(eof_at(cur, base_offset, 4))
    Some(b) => b
  }
  if blend_signature != @spec.signature_resource &&
    blend_signature != @spec.signature_resource_psb {
    return Err(
      @error.PsdError::BadResourceSignature(blend_offset, blend_signature),
    )
  }
  let blend_key = match cur.read_bytes(4) {
    None => return Err(eof_at(cur, base_offset, 4))
    Some(b) => @io.latin1_to_string(b)
  }
  let opacity = match cur.read_u8_int() {
    None => return Err(eof_at(cur, base_offset, 1))
    Some(v) => v
  }
  let clipping = match cur.read_u8_int() {
    None => return Err(eof_at(cur, base_offset, 1))
    Some(v) => v
  }
  let flags = match cur.read_u8_int() {
    None => return Err(eof_at(cur, base_offset, 1))
    Some(v) => v
  }
  let filler = match cur.read_u8_int() {
    None => return Err(eof_at(cur, base_offset, 1))
    Some(v) => v
  }
  let extra_len = match cur.read_u32_be() {
    None => return Err(eof_at(cur, base_offset, 4))
    Some(v) => v
  }
  let extra_left = cur.remaining().to_int64()
  if extra_len < 0 || extra_len > extra_left || extra_len > 0x7FFFFFFFL {
    return Err(
      @error.PsdError::TruncatedSection(
        "Layer record extra data", extra_len, extra_left,
      ),
    )
  }
  let extra_start = cur.position().to_int64()
  let extra_end = extra_start + extra_len
  let mask_data = match
    read_bounded_block(cur, extra_end, "Layer mask data", base_offset) {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  let blending_ranges = match
    read_bounded_block(cur, extra_end, "Layer blending ranges", base_offset) {
    Err(e) => return Err(e)
    Ok(b) => b
  }
  let name = match read_layer_name(cur, extra_end, base_offset) {
    Err(e) => return Err(e)
    Ok(s) => s
  }
  let rest_start = cur.position().to_int64()
  let rest_len = extra_end - rest_start
  if rest_len < 0 ||
    rest_len > cur.remaining().to_int64() ||
    rest_len > 0x7FFFFFFFL {
    return Err(
      @error.PsdError::Malformed(
        "layer record extra data runs past its declared length",
      ),
    )
  }
  let rest = match cur.read_bytes(rest_len.to_int()) {
    None => return Err(eof_at(cur, base_offset, rest_len.to_int()))
    Some(b) => b
  }
  let tagged = match
    TaggedBlocks::parse(rest, is_psb, base_offset + rest_start) {
    Err(e) => return Err(e)
    Ok(t) => t
  }
  Ok({
    rect,
    channels,
    blend_signature,
    blend_key,
    opacity,
    clipping,
    flags,
    filler,
    mask_data,
    blending_ranges,
    name,
    tagged_blocks: tagged.items(),
    extra_trailing: tagged.trailing(),
  })
}

///|
/// 读图层名：1 字节长度 + Latin-1 内容，整体补齐到 4 字节。
///
/// 名字可能为空（占 4 字节：长度 0 + 3 个补齐），也可能刚好顶到
/// 附加数据末尾而没有补齐字节；两种都接受。
fn read_layer_name(
  cur : @io.Reader,
  end : Int64,
  base_offset : Int64,
) -> Result[String, @error.PsdError] {
  if cur.position().to_int64() >= end {
    return Ok("")
  }
  let len = match cur.read_u8_int() {
    None => return Ok("")
    Some(v) => v
  }
  if cur.position().to_int64() + len.to_int64() > end {
    return Err(
      @error.PsdError::Malformed("layer name length \{len} exceeds extra data"),
    )
  }
  let body = match cur.read_bytes(len) {
    None => return Err(eof_at(cur, base_offset, len))
    Some(b) => b
  }
  let pad = (4 - (1 + len) % 4) % 4
  if pad > 0 && cur.position().to_int64() + pad.to_int64() <= end {
    let _ = cur.skip(pad)
  }
  Ok(@io.latin1_to_string(body))
}
