///|
/// Layer Info 分区：图层计数 + 全部图层记录 + 通道图像数据。
///
/// 结构：
///
/// ```text
/// 长度(4, PSB 为 8) | 图层计数(2, 有符号) | 图层记录 × N | 通道数据 × N × M
/// ```
///
/// 图层计数为负表示首个 Alpha 通道携带合并结果的透明度，取绝对值才是层数。
/// 长度字段包含图层计数、全部记录与通道数据；PSB 下长度字段本身是 8 字节。
pub struct LayerInfo {
  raw_layer_count : Int32
  layers : Array[LayerRecord]
  channel_data_start : Int64
  /// 整个 Layer Info 主体，通道数据按记录里的偏移从这里切出。
  body : Bytes
  trailing : Bytes
}

///|
/// 解析带长度字段的 Layer Info 分区。
pub fn LayerInfo::parse(
  data : Bytes,
  is_psb : Bool,
  base_offset : Int64,
) -> Result[LayerInfo, @error.PsdError] {
  let cur = @io.Reader::new(data)
  parse_layer_info_from(cur, is_psb, base_offset)
}

///|
/// 从共享游标解析 Layer Info，成功后游标停在分区末尾。
pub fn parse_layer_info_from(
  cur : @io.Reader,
  is_psb : Bool,
  base_offset : Int64,
) -> Result[LayerInfo, @error.PsdError] {
  let width = if is_psb { 8 } else { 4 }
  let len = match read_length_value(cur, width) {
    None => return Err(eof_at(cur, base_offset, width))
    Some(v) => v
  }
  if len == 0 {
    return Ok(LayerInfo::empty())
  }
  if len < 0 || len > cur.remaining().to_int64() || len > 0x7FFFFFFFL {
    return Err(
      @error.PsdError::TruncatedSection(
        "Layer info",
        len,
        cur.remaining().to_int64(),
      ),
    )
  }
  let body_start = base_offset + cur.position().to_int64()
  let body = match cur.read_bytes(len.to_int()) {
    None => return Err(eof_at(cur, base_offset, len.to_int()))
    Some(b) => b
  }
  LayerInfo::parse_body(body, is_psb, body_start)
}

///|
/// 解析不含外层长度字段的 Layer Info 主体。
///
/// 16/32 位文档把同一段结构放进 `Lr16` / `Lr32` 附加信息块，那里没有
/// 外层长度字段，因此需要这个入口。
pub fn LayerInfo::parse_body(
  data : Bytes,
  is_psb : Bool,
  base_offset : Int64,
) -> Result[LayerInfo, @error.PsdError] {
  if data.length() == 0 {
    return Ok(LayerInfo::empty())
  }
  let cur = @io.Reader::new(data)
  let raw_count = match cur.read_i16_be() {
    None => return Err(eof_at(cur, base_offset, 2))
    Some(v) => v
  }
  let count = if raw_count < 0 { -raw_count } else { raw_count }
  let layers : Array[LayerRecord] = []
  for _ in 0..<count {
    let record = match parse_layer_record(cur, is_psb, base_offset) {
      Err(e) => return Err(e)
      Ok(r) => r
    }
    layers.push(record)
  }
  // 记录之后是通道数据，顺序与每条记录的通道表一致。
  let channel_data_start = cur.position().to_int64()
  for layer in layers {
    for channel in layer.channels() {
      let offset = cur.position().to_int64()
      channel.set_data_offset(offset)
      let len = channel.data_length()
      if len < 0 || len > cur.remaining().to_int64() || len > 0x7FFFFFFFL {
        return Err(
          @error.PsdError::TruncatedSection(
            "Channel image data",
            len,
            cur.remaining().to_int64(),
          ),
        )
      }
      if !cur.skip(len.to_int()) {
        return Err(
          @error.PsdError::UnexpectedEof(
            (base_offset + cur.position().to_int64()).to_int(),
            len.to_int(),
            cur.remaining(),
          ),
        )
      }
    }
  }
  Ok({
    raw_layer_count: raw_count,
    layers,
    channel_data_start,
    body: data,
    trailing: cur.rest(),
  })
}

///|
/// 空 Layer Info。
pub fn LayerInfo::empty() -> LayerInfo {
  {
    raw_layer_count: 0,
    layers: [],
    channel_data_start: 0L,
    body: b"",
    trailing: b"",
  }
}

///|
/// 图层数（已取绝对值）。
pub fn LayerInfo::count(self : LayerInfo) -> Int32 {
  self.layers.length()
}

///|
/// 文件里的原始图层计数，负数表示首通道带合并透明度。
pub fn LayerInfo::raw_layer_count(self : LayerInfo) -> Int32 {
  self.raw_layer_count
}

///|
/// 首通道是否携带合并结果的透明信息。
pub fn LayerInfo::has_transparency_merged(self : LayerInfo) -> Bool {
  self.raw_layer_count < 0
}

///|
/// 全部图层记录，文件顺序（自下而上）。
pub fn LayerInfo::layers(self : LayerInfo) -> Array[LayerRecord] {
  self.layers
}

///|
/// 通道数据在 Layer Info 数据内的起始偏移。
pub fn LayerInfo::channel_data_start(self : LayerInfo) -> Int64 {
  self.channel_data_start
}

///|
/// 按通道信息表切出一段通道数据的原始字节（含 2 字节压缩方式）。
///
/// 记录里的偏移与长度都相对 Layer Info 主体，越界或尚未回填偏移时返回 `None`。
pub fn LayerInfo::channel_data(
  self : LayerInfo,
  channel : LayerChannel,
) -> Bytes? {
  let start = channel.data_offset()
  let len = channel.data_length()
  if start < 0L || len < 0L || len > 0x7FFFFFFFL {
    return None
  }
  let end = start + len
  if end > self.body.length().to_int64() {
    return None
  }
  Some(self.body[start.to_int():end.to_int()].to_owned())
}

///|
/// 通道数据之后的残余字节（通常是对齐填充）。
pub fn LayerInfo::trailing(self : LayerInfo) -> Bytes {
  self.trailing
}

///|
/// 手写 Show。
pub impl Show for LayerInfo with fn output(self, logger) {
  let suffix = if self.has_transparency_merged() {
    ", merged transparency"
  } else {
    ""
  }
  logger.write_string("\{self.layers.length()} layer(s)\{suffix}")
}
