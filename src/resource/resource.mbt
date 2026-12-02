///|
/// 图像资源块分派层。
///
/// 每个块的结构是：
///
/// ```text
/// 8BIM / 8B64 | 资源 ID (2) | Pascal 名（偶数对齐） | 长度 (4) | 数据 | 偶数对齐填充
/// ```
///
/// 三处容易出错的地方，都来自真实样本验证：
///
/// 1. **Pascal 名的对齐**算的是 `1 + 长度`，空名占 `00 00` 两个字节。
///    少读或多读这 1 字节，后面的长度字段就整体错位。
/// 2. **长度字段恒为 4 字节**，即使 PSB 也一样——这与 Layer and Mask 分区
///    在 PSB 下变 8 字节的规则不同，很容易被顺带的「版本差异」直觉带错。
/// 3. **块数据之后要补齐到偶数**。多数块的数据长度本身就是偶数，
///    所以这一条在简单样本上看不出问题，一旦遇到奇数长度的块（如 `1058`）
///    后续所有块都会解析失败。
///
/// 未知 ID 的处理原则是**原样保留**：不认识的块不能丢，
/// 否则写盘往返会破坏用户的文件，而 PSD 里恰恰有大量厂商私有块（如 4000 / 4001）。
pub struct ImageResource {
  /// `8BIM`（常规）或 `8B64`（PSB）。
  signature : Bytes
  /// 资源 ID，决定数据类型与语义。
  id : Int32
  /// 资源名，通常是空串。按 Latin-1 解码。
  name : String
  /// 块数据原样字节。这是写盘往返的唯一依据。
  data : Bytes
}

///|
/// 新建一个图像资源块（写盘用）。数据按原样写出，不做校验。
pub fn ImageResource::new(
  signature : Bytes,
  id : Int32,
  name : String,
  data : Bytes,
) -> ImageResource {
  { signature, id, name, data, }
}

///|
/// 一个分区的全部图像资源块。
pub struct ImageResources {
  items : Array[ImageResource]
  /// 分区末尾未参与解析的残余字节。正常文件为空；
  /// 非空说明文件被追加过内容或长度字段有误，交给上层 `validate` 判定。
  trailing : Bytes
}

///|
/// 解析图像资源分区。
///
/// 传入的是分区**内容**（不含分区长度字段本身）。
pub fn ImageResources::parse(
  data : Bytes,
) -> Result[ImageResources, @error.PsdError] {
  ImageResources::parse_at(data, 0L)
}

///|
/// 解析图像资源分区，并给错误信息一个绝对偏移基准。
///
/// `base_offset` 是 `data` 在文件中的起始偏移，只影响错误信息里的偏移数值，
/// 不影响解析逻辑。这样诊断能直接指向文件里的真实位置而不是分区内偏移。
pub fn ImageResources::parse_at(
  data : Bytes,
  base_offset : Int64,
) -> Result[ImageResources, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let items : Array[ImageResource] = []
  // 一个块的最小长度：签名 4 + ID 2 + 名长度 1 + 名填充 1 + 长度字段 4 = 12。
  while cur.remaining() >= 12 {
    let block_offset = base_offset + cur.position().to_int64()
    let signature = match cur.read_bytes(4) {
      None => return Err(eof_at(cur, base_offset, 4))
      Some(b) => b
    }
    if signature != @spec.signature_resource &&
      signature != @spec.signature_resource_psb {
      return Err(@error.PsdError::BadResourceSignature(block_offset, signature))
    }
    let id = match cur.read_u16_be() {
      None => return Err(eof_at(cur, base_offset, 2))
      Some(v) => v
    }
    let name = match cur.read_pascal_string() {
      None => return Err(eof_at(cur, base_offset, 2))
      Some(s) => s
    }
    let size = match cur.read_u32_be_i32() {
      None => return Err(eof_at(cur, base_offset, 4))
      Some(v) => v
    }
    if size < 0 {
      return Err(
        @error.PsdError::InvalidValue("image resource size", size.to_int64()),
      )
    }
    let body = match cur.read_bytes(size) {
      None => return Err(eof_at(cur, base_offset, size))
      Some(b) => b
    }
    items.push({ signature, id, name, data: body, })
    // 块数据补齐到偶数。先判剩余，避免最后一个块的数据恰好结束在分区末尾
    // （某些写盘工具不写填充字节）时误报截断。
    if cur.position() % 2 == 1 && cur.remaining() >= 1 {
      let _ = cur.skip(1)
    }
  }
  Ok({ items, trailing: cur.rest(), })
}

///|
/// 资源块个数。
pub fn ImageResources::count(self : ImageResources) -> Int32 {
  self.items.length()
}

///|
/// 按解析顺序取出全部资源块。
pub fn ImageResources::items(self : ImageResources) -> Array[ImageResource] {
  self.items
}

///|
/// 未解析的残余字节。
pub fn ImageResources::trailing(self : ImageResources) -> Bytes {
  self.trailing
}

///|
/// 分区内容是否被完整消费（没有残余）。
pub fn ImageResources::is_fully_consumed(self : ImageResources) -> Bool {
  self.trailing.length() == 0
}

///|
/// 按 ID 找第一个匹配的资源块。PSD 允许同 ID 出现多次，需要全部时用 `all_of`。
pub fn ImageResources::find(
  self : ImageResources,
  id : Int32,
) -> ImageResource? {
  for item in self.items {
    if item.id == id {
      return Some(item)
    }
  }
  None
}

///|
/// 是否含指定 ID 的资源块。
pub fn ImageResources::has(self : ImageResources, id : Int32) -> Bool {
  match self.find(id) {
    Some(_) => true
    None => false
  }
}

///|
/// 按 ID 取出所有匹配的资源块。
pub fn ImageResources::all_of(
  self : ImageResources,
  id : Int32,
) -> Array[ImageResource] {
  let out : Array[ImageResource] = []
  for item in self.items {
    if item.id == id {
      out.push(item)
    }
  }
  out
}

///|
/// 全部资源 ID，按出现顺序。
pub fn ImageResources::ids(self : ImageResources) -> Array[Int32] {
  let out : Array[Int32] = []
  for item in self.items {
    out.push(item.id)
  }
  out
}

///|
/// 规范定义的资源块类别。用于按 ID 分派，未知 ID 归为 `Unknown`。
#derive(Debug, Eq)
pub(all) enum ResourceKind {
  /// 1005：分辨率信息。
  Resolution
  /// 1006：Alpha 通道名。
  AlphaNames
  /// 1033：旧版缩略图。
  ThumbnailLegacy
  /// 1036：缩略图。
  Thumbnail
  /// 1039：ICC 色彩配置文件。
  IccProfile
  /// 1050：切片信息。
  Slices
  /// 1057：版本信息。
  Version
  /// 1060：XMP 元数据。
  XmpMetadata
  /// 未在支持列表里的 ID，按不透明字节透传。
  Unknown
}

///|
/// 按资源 ID 分派到类别。
///
/// 只覆盖本项目显式处理的 ID。PSD 规范定义的资源 ID 远不止这些
/// （还有 1000–1099 与 4000–4999 的大批厂商私有块），
/// 未覆盖的一律 `Unknown` 原样保留。
pub fn ResourceKind::from_id(id : Int32) -> ResourceKind {
  match id {
    1005 => Resolution
    1006 => AlphaNames
    1033 => ThumbnailLegacy
    1036 => Thumbnail
    1039 => IccProfile
    1050 => Slices
    1057 => Version
    1060 => XmpMetadata
    _ => Unknown
  }
}

///|
/// 回到资源 ID。`Unknown` 没有对应 ID，返回 -1。
pub fn ResourceKind::id(self : ResourceKind) -> Int32 {
  match self {
    Resolution => 1005
    AlphaNames => 1006
    ThumbnailLegacy => 1033
    Thumbnail => 1036
    IccProfile => 1039
    Slices => 1050
    Version => 1057
    XmpMetadata => 1060
    Unknown => -1
  }
}

///|
/// 手写 Show：类别英文名，与 PSD 文档一致，便于对照。
pub impl Show for ResourceKind with fn output(self, logger) {
  logger.write_string(
    match self {
      Resolution => "ResolutionInfo"
      AlphaNames => "AlphaChannelNames"
      ThumbnailLegacy => "ThumbnailLegacy"
      Thumbnail => "Thumbnail"
      IccProfile => "IccProfile"
      Slices => "Slices"
      Version => "VersionInfo"
      XmpMetadata => "XmpMetadata"
      Unknown => "Unknown"
    },
  )
}

///|
/// 该资源块的类别。
pub fn ImageResource::kind(self : ImageResource) -> ResourceKind {
  ResourceKind::from_id(self.id)
}

///|
/// 块数据字节数。
pub fn ImageResource::size(self : ImageResource) -> Int32 {
  self.data.length()
}

///|
/// 手写 Show：`ID 类别 名称 N bytes`。
pub impl Show for ImageResource with fn output(self, logger) {
  logger.write_string(
    "\{self.id} \{self.kind()} \{if self.name == "" { "(unnamed)" } else { self.name }} \{self.data.length()} byte(s)",
  )
}

///|
/// 构造一条「数据不足」错误。
fn eof_at(cur : @io.Reader, base : Int64, need : Int32) -> @error.PsdError {
  @error.PsdError::UnexpectedEof(
    (base + cur.position().to_int64()).to_int(),
    need,
    cur.remaining(),
  )
}
