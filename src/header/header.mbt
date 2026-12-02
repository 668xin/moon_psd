///|
/// 文件头（固定 26 字节），整个文档的唯一可靠入口。
///
/// 解析顺序严格按规范：签名 → 版本 → 6 字节保留 → 通道数 → 高 → 宽 → 位深 → 色彩模式。
/// 注意**高在前、宽在后**——这是最容易写反的一处，而且写反了往往不报错，
/// 只是后续按行读通道时整体错位。
pub struct FileHeader {
  /// 1 = PSD，2 = PSB。分区长度字段的宽度取决于它。
  version : Int32
  /// 通道数，**含** Alpha。
  channels : Int32
  /// 行数。
  height : Int32
  /// 列数。
  width : Int32
  depth : @spec.Depth
  color_mode : @spec.ColorMode
  /// 6 字节保留字段，规范要求全零。原样保留以便写盘时逐字节还原。
  reserved : Bytes
}

///|
/// 从字节串开头解析文件头。
///
/// 所有失败都返回带偏移的结构化错误，不做静默纠正：
/// 位深读到 7、色彩模式读到 5 这类越界值会明确报 `InvalidValue`，
/// 而不是被宽松映射成 8 位 / RGB 后再在几十行之后以「通道数据长度不符」的形式爆出来。
pub fn FileHeader::parse(data : Bytes) -> Result[FileHeader, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let signature = match cur.read_bytes(4) {
    None => return Err(eof_at(cur, 4))
    Some(b) => b
  }
  if signature != @spec.signature_psd {
    return Err(@error.PsdError::BadSignature(signature))
  }
  let version = match cur.read_u16_be() {
    None => return Err(eof_at(cur, 2))
    Some(v) => v
  }
  // 只接受 1 和 2。曾经出现过把 3 当 PSD 处理的实现，后果是整份文件按错宽度解析。
  if version != 1 && version != 2 {
    return Err(@error.PsdError::UnsupportedVersion(version))
  }
  let reserved = match cur.read_bytes(6) {
    None => return Err(eof_at(cur, 6))
    Some(b) => b
  }
  let channels = match cur.read_u16_be() {
    None => return Err(eof_at(cur, 2))
    Some(v) => v
  }
  let height = match cur.read_u32_be_i32() {
    None => return Err(eof_at(cur, 4))
    Some(v) => v
  }
  let width = match cur.read_u32_be_i32() {
    None => return Err(eof_at(cur, 4))
    Some(v) => v
  }
  let depth_raw = match cur.read_u16_be() {
    None => return Err(eof_at(cur, 2))
    Some(v) => v
  }
  if !@spec.Depth::is_valid(depth_raw) {
    return Err(@error.PsdError::InvalidValue("depth", depth_raw.to_int64()))
  }
  let mode_raw = match cur.read_u16_be() {
    None => return Err(eof_at(cur, 2))
    Some(v) => v
  }
  if !@spec.ColorMode::is_valid(mode_raw) {
    return Err(@error.PsdError::InvalidValue("color mode", mode_raw.to_int64()))
  }
  Ok({
    version,
    channels,
    height,
    width,
    depth: @spec.Depth::from_int(depth_raw),
    color_mode: @spec.ColorMode::from_int(mode_raw),
    reserved,
  })
}

///|
/// 构造一个文件头。保留字段填 6 个零，与所有实测样本一致。
///
/// `version` 传 2 时即 PSB，会连带影响 Layer and Mask 长度字段宽度。
pub fn FileHeader::new(
  version : Int32,
  channels : Int32,
  height : Int32,
  width : Int32,
  depth : @spec.Depth,
  color_mode : @spec.ColorMode,
) -> FileHeader {
  {
    version,
    channels,
    height,
    width,
    depth,
    color_mode,
    reserved: b"\x00\x00\x00\x00\x00\x00",
  }
}

///|
/// 是否为 PSB（大文档）格式。
///
/// 这个判断决定了三件事：Layer and Mask 分区长度字段是 4 还是 8 字节、
/// RLE 行长度表每行是 2 还是 4 字节、最大画布尺寸上限。
pub fn FileHeader::is_psb(self : FileHeader) -> Bool {
  self.version == 2
}

///|
/// 像素总数（宽 × 高），用 `Int64` 避免大画布溢出。
pub fn FileHeader::pixel_count(self : FileHeader) -> Int64 {
  self.width.to_int64() * self.height.to_int64()
}

///|
/// 每个通道样本占多少字节：8 位 1 字节、16 位 2 字节、32 位 4 字节。
///
/// 1 位位图返回 1——它是按位打包的，不按字节寻址，
/// 真实占用量要按 `ceil(width / 8)` 另算（见 `channel_bytes_per_row`）。
pub fn FileHeader::bytes_per_sample(self : FileHeader) -> Int32 {
  match self.depth {
    @spec.Depth::Bit1 => 1
    @spec.Depth::Bit8 => 1
    @spec.Depth::Bit16 => 2
    @spec.Depth::Bit32 => 4
  }
}

///|
/// 单个通道的一行原始数据占多少字节（未压缩）。
///
/// 1 位位图按 8 像素 1 字节向上取整，其余按 `宽 × 每样本字节`。
pub fn FileHeader::channel_bytes_per_row(self : FileHeader) -> Int64 {
  match self.depth {
    @spec.Depth::Bit1 => (self.width.to_int64() + 7) / 8
    _ => self.width.to_int64() * self.bytes_per_sample().to_int64()
  }
}

///|
/// 生成 26 字节文件头。
///
/// 与 `FileHeader::parse` 对称：`parse` 能读的，`write` 一定写得回；
/// 写出来的字节再 `parse` 一次必须得到相等的头（往返测试覆盖这一点）。
pub fn FileHeader::write(self : FileHeader) -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(@spec.signature_psd)
  w.write_u16_be(self.version)
  if self.reserved.length() == 6 {
    w.write_bytes(self.reserved)
  } else {
    // 保留字段必须是 6 字节；长度不对时补零/截断，宁可写出规范文件也不写出错位文件。
    let mut i = 0
    while i < 6 {
      let b = if i < self.reserved.length() { self.reserved[i] } else { 0 }
      w.write_u8(b.to_int() & 0xFF)
      i = i + 1
    }
  }
  w.write_u16_be(self.channels)
  w.write_u32_be_i32(self.height)
  w.write_u32_be_i32(self.width)
  w.write_u16_be(self.depth.to_int())
  w.write_u16_be(self.color_mode.to_int())
  w.to_bytes()
}

///|
/// 手写 Show：一行式摘要，CLI 直接打印。
pub impl Show for FileHeader with fn output(self, logger) {
  logger.write_string(
    "\{if self.is_psb() { "PSB" } else { "PSD" }} \{self.width}x\{self.height}, \{self.channels} channel(s), \{self.depth} depth, \{self.color_mode} mode",
  )
}

///|
/// 构造一条「数据不足」错误，自动带上当前偏移与剩余字节数。
fn eof_at(cur : @io.Reader, need : Int32) -> @error.PsdError {
  @error.PsdError::UnexpectedEof(cur.position(), need, cur.remaining())
}
