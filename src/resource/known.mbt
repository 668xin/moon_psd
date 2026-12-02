///|
/// 已知资源块的结构化解析。
///
/// 原则：**能确定结构的才解析，不确定的一律保留原始字节**。
/// 每个解析函数都要求数据长度足够，长度不足时返回 `UnexpectedEof`，
/// 而不是「读到多少算多少」——后者会让一个损坏的块伪装成解析成功。

///|
/// 分辨率信息（资源 ID 1005），固定 16 字节。
///
/// ```text
/// 水平分辨率(4, 16.16 定点) 水平单位(2) 宽度单位(2)
/// 垂直分辨率(4, 16.16 定点) 垂直单位(2) 高度单位(2)
/// ```
///
/// 分辨率是 16.16 定点数：`0x00480000` = 72.0。用浮点直接存会丢精度，
/// 所以解析成 `Double` 但保留原始定点语义（除以 65536 是精确的二进制运算）。
pub struct ResolutionInfo {
  hres : Double
  /// 1 = 每英寸像素，2 = 每厘米像素。
  hres_unit : Int32
  width_unit : Int32
  vres : Double
  vres_unit : Int32
  height_unit : Int32
}

///|
/// 解析分辨率信息块。要求至少 16 字节。
pub fn ResolutionInfo::parse(
  data : Bytes,
) -> Result[ResolutionInfo, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let hres = match cur.read_fixed_16_16() {
    None => return Err(short_block("ResolutionInfo", 16, data.length()))
    Some(v) => v
  }
  let hres_unit = match cur.read_u16_be() {
    None => return Err(short_block("ResolutionInfo", 16, data.length()))
    Some(v) => v
  }
  let width_unit = match cur.read_u16_be() {
    None => return Err(short_block("ResolutionInfo", 16, data.length()))
    Some(v) => v
  }
  let vres = match cur.read_fixed_16_16() {
    None => return Err(short_block("ResolutionInfo", 16, data.length()))
    Some(v) => v
  }
  let vres_unit = match cur.read_u16_be() {
    None => return Err(short_block("ResolutionInfo", 16, data.length()))
    Some(v) => v
  }
  let height_unit = match cur.read_u16_be() {
    None => return Err(short_block("ResolutionInfo", 16, data.length()))
    Some(v) => v
  }
  Ok({ hres, hres_unit, width_unit, vres, vres_unit, height_unit, })
}

///|
/// 一行摘要：`72 x 72 ppi`。单位按 1 = 英寸、2 = 厘米映射。
///
/// 分辨率保留两位小数：16.16 定点数并不总能精确落在整数上，
/// 实测 `32bit.psd` 的原始值是 71.99998474121094，直接打印会像坏数据。
pub fn ResolutionInfo::describe(self : ResolutionInfo) -> String {
  let unit = if self.hres_unit == 2 { "ppcm" } else { "ppi" }
  "\{round2(self.hres)} x \{round2(self.vres)} \{unit}"
}

///|
/// 保留两位小数。
fn round2(value : Double) -> Double {
  @double.round(value * 100.0) / 100.0
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for ResolutionInfo with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 缩略图（资源 ID 1033 / 1036），28 字节头 + 图像数据。
///
/// ```text
/// 格式(4) 宽(4) 高(4) 行字节数(4) 总大小(4) 压缩后大小(4) 每像素位数(2) 平面数(2)
/// ```
///
/// 格式 1 表示 JPEG，此时后面 28 字节之外的 `压缩后大小` 字节就是 JPEG 流本身，
/// 可以原样取出写成 `.jpg` 查看。
pub struct ThumbnailResource {
  /// 0 = 原始 RGB，1 = JPEG。
  format : Int32
  width : Int32
  height : Int32
  width_bytes : Int32
  /// 未压缩数据总大小（规范定义为 宽 × 高 × 平面数 × 每像素位数 / 8）。
  total_size : Int32
  compressed_size : Int32
  bits_per_pixel : Int32
  planes : Int32
  /// 头之后的图像数据（JPEG 时可直接落盘）。
  data : Bytes
}

///|
/// 解析缩略图块。要求至少 28 字节头。
pub fn ThumbnailResource::parse(
  data : Bytes,
) -> Result[ThumbnailResource, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let format = match cur.read_u32_be_i32() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let width = match cur.read_u32_be_i32() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let height = match cur.read_u32_be_i32() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let width_bytes = match cur.read_u32_be_i32() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let total_size = match cur.read_u32_be_i32() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let compressed_size = match cur.read_u32_be_i32() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let bits_per_pixel = match cur.read_u16_be() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  let planes = match cur.read_u16_be() {
    None => return Err(short_block("Thumbnail", 28, data.length()))
    Some(v) => v
  }
  Ok({
    format,
    width,
    height,
    width_bytes,
    total_size,
    compressed_size,
    bits_per_pixel,
    planes,
    data: cur.rest(),
  })
}

///|
/// 该缩略图是否是 JPEG 编码。
pub fn ThumbnailResource::is_jpeg(self : ThumbnailResource) -> Bool {
  self.format == 1
}

///|
/// 一行摘要：`101x55 JPEG, 649 byte(s)`。不打印图像数据本身。
pub fn ThumbnailResource::describe(self : ThumbnailResource) -> String {
  "\{self.width}x\{self.height} \{if self.is_jpeg() { "JPEG" } else { "raw" }}, \{self.compressed_size} byte(s)"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for ThumbnailResource with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 版本信息（资源 ID 1057）。
///
/// ```text
/// 版本(4) 含合并数据(1) 写入方(Unicode 串) 读取方(Unicode 串) 文件版本(4)
/// ```
///
/// 实测 `1layer.psb` 读出：版本 1、写入方 `Adobe Photoshop`、
/// 读取方 `Adobe Photoshop CC 2017`、文件版本 1，共 93 字节。
/// 注意 Unicode 串从偏移 5 开始，**没有**对齐填充。
pub struct VersionInfo {
  version : Int32
  has_real_merged_data : Bool
  writer_name : String
  reader_name : String
  file_version : Int32
}

///|
/// 解析版本信息块。
pub fn VersionInfo::parse(data : Bytes) -> Result[VersionInfo, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let version = match cur.read_u32_be_i32() {
    None => return Err(short_block("VersionInfo", 13, data.length()))
    Some(v) => v
  }
  let merged = match cur.read_u8_int() {
    None => return Err(short_block("VersionInfo", 13, data.length()))
    Some(v) => v
  }
  let writer_name = match cur.read_unicode_string() {
    None =>
      return Err(short_block("VersionInfo writer name", 4, cur.remaining()))
    Some(v) => v
  }
  let reader_name = match cur.read_unicode_string() {
    None =>
      return Err(short_block("VersionInfo reader name", 4, cur.remaining()))
    Some(v) => v
  }
  let file_version = match cur.read_u32_be_i32() {
    None =>
      return Err(short_block("VersionInfo file version", 4, cur.remaining()))
    Some(v) => v
  }
  Ok({
    version,
    has_real_merged_data: merged != 0,
    writer_name,
    reader_name,
    file_version,
  })
}

///|
/// 一行摘要：`Adobe Photoshop -> Adobe Photoshop CC 2017 (v1)`。
pub fn VersionInfo::describe(self : VersionInfo) -> String {
  "\{self.writer_name} -> \{self.reader_name} (v\{self.file_version})"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for VersionInfo with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 解析 Alpha 通道名列表（资源 ID 1006）。
///
/// 内容是一串 Pascal 字符串首尾相接，没有计数前缀，只能读到分区末尾为止。
/// 通常只有 1–2 个名字，所以线性解析足够。
pub fn parse_alpha_channel_names(
  data : Bytes,
) -> Result[Array[String], @error.PsdError] {
  let cur = @io.Reader::new(data)
  let out : Array[String] = []
  while cur.remaining() > 0 {
    let name = match cur.read_pascal_string() {
      None => return Err(short_block("AlphaChannelNames", 2, cur.remaining()))
      Some(v) => v
    }
    out.push(name)
  }
  Ok(out)
}

///|
/// 该资源块的可读摘要。按 ID 分派到对应的解析函数。
///
/// 解析失败时降级为「N 字节」而不是报错——`info` 命令的目的是让用户
/// 看到文件里大致有什么，单个块结构异常不应该让整次输出失败。
pub fn ImageResource::summary(self : ImageResource) -> String {
  match self.kind() {
    Resolution =>
      match ResolutionInfo::parse(self.data) {
        Ok(r) => r.describe()
        Err(_) => opaque_summary(self.data)
      }
    Thumbnail | ThumbnailLegacy =>
      match ThumbnailResource::parse(self.data) {
        Ok(t) => t.describe()
        Err(_) => opaque_summary(self.data)
      }
    Version =>
      match VersionInfo::parse(self.data) {
        Ok(v) => v.describe()
        Err(_) => opaque_summary(self.data)
      }
    AlphaNames =>
      match parse_alpha_channel_names(self.data) {
        Ok(names) =>
          if names.length() == 0 {
            "no names"
          } else {
            let sb = StringBuilder()
            for i in 0..<names.length() {
              if i > 0 {
                sb.write_string(", ")
              }
              sb.write_string(names[i])
            }
            sb.to_string()
          }
        Err(_) => opaque_summary(self.data)
      }
    IccProfile => "\{self.data.length()} byte(s) ICC profile"
    XmpMetadata => "\{self.data.length()} byte(s) XML"
    Slices => "\{self.data.length()} byte(s) slices"
    Unknown => opaque_summary(self.data)
  }
}

///|
/// 不透明数据的统一描述。
fn opaque_summary(data : Bytes) -> String {
  "\{data.length()} byte(s)"
}

///|
/// 构造一条「块长度不足」错误。参数依次为：块名、期望长度、实际长度。
fn short_block(
  name : String,
  expected : Int32,
  actual : Int32,
) -> @error.PsdError {
  @error.PsdError::Malformed(
    "\{name} needs at least \{expected} byte(s), got \{actual}",
  )
}
