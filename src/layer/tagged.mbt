///|
/// 附加信息块（tagged block）。
///
/// 结构：
///
/// ```text
/// 签名(4, 8BIM / 8B64) | tag(4) | 长度(4, PSB 特定 tag 为 8) | 数据 | 补齐到 4 字节
/// ```
///
/// 两个版本差异容易记错：
///
/// 1. **只有特定 tag 在 PSB 下把长度字段加宽到 8 字节**（见 `@spec.tagged_block_length_width`），
///    不是整个块的所有字段都变宽。按「PSB 一律 8 字节」读会让 `luni` / `lsct` 整体错位。
/// 2. **数据按 4 字节对齐**。这也是资源块（按 2 字节对齐）与附加信息块不能共用
///    解析循环的原因。
///
/// 未知 tag 一律原样保留：真实 PSD 里有大量厂商私有 tag（`lnsr`、`fxrp`、`TySh` 等），
/// 丢掉任何一个都会让写盘往返破坏用户的文件。
pub struct TaggedBlock {
  signature : Bytes
  key : String
  data : Bytes
  /// 数据在文件内的绝对偏移，仅用于诊断。
  data_offset : Int64
}

///|
/// 一组附加信息块，外加末尾未参与解析的残余字节。
pub struct TaggedBlocks {
  items : Array[TaggedBlock]
  trailing : Bytes
}

///|
/// 解析一段连续的附加信息块。
///
/// `base_offset` 是 `data` 在文件中的起始偏移，只影响错误信息里的偏移数值。
pub fn TaggedBlocks::parse(
  data : Bytes,
  is_psb : Bool,
  base_offset : Int64,
) -> Result[TaggedBlocks, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let items : Array[TaggedBlock] = []
  while cur.remaining() > 0 {
    // 块末端的零填充不是错误，消费掉即可。
    if rest_is_zero(cur) {
      let _ = cur.skip(cur.remaining())
      break
    }
    // 不足一个最小块（签名 4 + tag 4）的残余字节留给调用方判断。
    if cur.remaining() < 8 {
      break
    }
    let block_start = cur.position()
    let block_offset = base_offset + block_start.to_int64()
    let signature = match cur.read_bytes(4) {
      None => {
        let _ = cur.seek(block_start)
        break
      }
      Some(b) => b
    }
    if signature != @spec.signature_resource &&
      signature != @spec.signature_resource_psb {
      // 常见于「块之间有多余填充」的第三方文件。停在这里，
      // 把剩余字节留给 trailing，而不是让整份文件解析失败。
      let _ = cur.seek(block_start)
      break
    }
    let key_bytes = match cur.read_bytes(4) {
      None => {
        let _ = cur.seek(block_start)
        break
      }
      Some(b) => b
    }
    let key = @io.latin1_to_string(key_bytes)
    let width = @spec.tagged_block_length_width(key, is_psb)
    let len = match read_length_value(cur, width) {
      None => {
        let _ = cur.seek(block_start)
        break
      }
      Some(v) => v
    }
    if len < 0 || len > cur.remaining().to_int64() || len > 0x7FFFFFFFL {
      let _ = cur.seek(block_start)
      break
    }
    let data_offset = block_offset + 8L + width.to_int64()
    let body = match cur.read_bytes(len.to_int()) {
      None => {
        let _ = cur.seek(block_start)
        break
      }
      Some(b) => b
    }
    items.push({ signature, key, data: body, data_offset, })
    // 数据是否补齐到 4 字节，不同写盘工具并不一致：
    // Photoshop 多数块补齐，部分第三方文件完全不补。这里两种都接受——
    // 先看当前位置，再看补齐后的位置，谁命中签名就用谁。
    let pad = (4 - len.to_int() % 4) % 4
    if pad > 0 {
      let data_end = cur.position()
      if peek_signature(cur, data_end) {
        ()
      } else if peek_signature(cur, data_end + pad) {
        let _ = cur.skip(pad)
      } else if rest_zero_from(cur, data_end) {
        let _ = cur.seek(data_end)
        let _ = cur.skip(cur.remaining())
        break
      } else {
        let _ = cur.seek(data_end)
        break
      }
    }
  }
  Ok({ items, trailing: cur.rest(), })
}

///|
/// 窥探指定位置是否为附加信息块签名，不移动游标。
fn peek_signature(cur : @io.Reader, pos : Int32) -> Bool {
  let save = cur.position()
  let ok = if cur.seek(pos) {
    match cur.read_bytes(4) {
      Some(b) =>
        b == @spec.signature_resource || b == @spec.signature_resource_psb
      None => false
    }
  } else {
    false
  }
  let _ = cur.seek(save)
  ok
}

///|
/// 从指定位置起剩余字节是否全为零，不移动游标。
fn rest_zero_from(cur : @io.Reader, pos : Int32) -> Bool {
  let save = cur.position()
  let zero = if cur.seek(pos) { rest_is_zero(cur) } else { false }
  let _ = cur.seek(save)
  zero
}

///|
/// 块个数。
pub fn TaggedBlocks::count(self : TaggedBlocks) -> Int32 {
  self.items.length()
}

///|
/// 全部块，按文件顺序。
pub fn TaggedBlocks::items(self : TaggedBlocks) -> Array[TaggedBlock] {
  self.items
}

///|
/// 未参与解析的残余字节。
pub fn TaggedBlocks::trailing(self : TaggedBlocks) -> Bytes {
  self.trailing
}

///|
/// 是否完整消费。
pub fn TaggedBlocks::is_fully_consumed(self : TaggedBlocks) -> Bool {
  self.trailing.length() == 0
}

///|
/// 按 tag 找第一个匹配的块。
pub fn TaggedBlocks::find(self : TaggedBlocks, key : String) -> TaggedBlock? {
  for item in self.items {
    if item.key == key {
      return Some(item)
    }
  }
  None
}

///|
/// 是否含指定 tag。
pub fn TaggedBlocks::has(self : TaggedBlocks, key : String) -> Bool {
  match self.find(key) {
    Some(_) => true
    None => false
  }
}

///|
/// 空块组。
pub fn TaggedBlocks::empty() -> TaggedBlocks {
  { items: [], trailing: b"", }
}

///|
/// 块签名（`8BIM` 或 `8B64`）。
pub fn TaggedBlock::signature(self : TaggedBlock) -> Bytes {
  self.signature
}

///|
/// 4 字符 tag。
pub fn TaggedBlock::key(self : TaggedBlock) -> String {
  self.key
}

///|
/// 块数据原样字节。
pub fn TaggedBlock::data(self : TaggedBlock) -> Bytes {
  self.data
}

///|
/// 数据在文件内的绝对偏移。
pub fn TaggedBlock::data_offset(self : TaggedBlock) -> Int64 {
  self.data_offset
}

///|
/// 数据字节数。
pub fn TaggedBlock::size(self : TaggedBlock) -> Int32 {
  self.data.length()
}

///|
/// 把数据按 4 字节大端无符号整数解释。数据不足 4 字节返回 `None`。
pub fn TaggedBlock::as_u32(self : TaggedBlock) -> Int32? {
  if self.data.length() < 4 {
    return None
  }
  @io.Reader::new(self.data).read_u32_be_i32()
}

///|
/// 把数据按 1 字节无符号整数解释。数据为空返回 `None`。
pub fn TaggedBlock::as_byte(self : TaggedBlock) -> Int32? {
  @io.Reader::new(self.data).read_u8_int()
}

///|
/// 把数据按 Unicode 字符串解释（`luni` 的形态）。
pub fn TaggedBlock::as_unicode_string(self : TaggedBlock) -> String? {
  @io.Reader::new(self.data).read_unicode_string()
}

///|
/// 把数据按 `lsct` 的分区类型解释。
///
/// 只有 0–3 是规范值，其他值返回 `None`，交由上层当作普通图层处理。
pub fn TaggedBlock::section_divider(self : TaggedBlock) -> Int32? {
  match self.as_u32() {
    None => None
    Some(v) =>
      if v >= @spec.section_divider_other && v <= @spec.section_divider_bounding {
        Some(v)
      } else {
        None
      }
  }
}

///|
/// 一行摘要：已知 tag 给出语义值，未知 tag 只报字节数。
pub fn TaggedBlock::describe(self : TaggedBlock) -> String {
  if self.key == @spec.tag_unicode_name {
    match self.as_unicode_string() {
      Some(name) => "luni \"\{name}\""
      None => "luni (\{self.data.length()} byte(s))"
    }
  } else if self.key == @spec.tag_section_divider {
    match self.section_divider() {
      Some(kind) => "lsct \{section_kind_label(kind)}"
      None => "lsct (invalid)"
    }
  } else if self.key == @spec.tag_layer_id {
    match self.as_u32() {
      Some(id) => "lyid \{id}"
      None => "lyid (invalid)"
    }
  } else {
    "\{self.key} (\{self.data.length()} byte(s))"
  }
}

///|
/// 分区类型的可读名。
fn section_kind_label(kind : Int32) -> String {
  if kind == @spec.section_divider_other {
    "other"
  } else if kind == @spec.section_divider_open_folder {
    "open folder"
  } else if kind == @spec.section_divider_closed_folder {
    "closed folder"
  } else {
    "bounding divider"
  }
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for TaggedBlock with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 手写 Show：块数与残余。
pub impl Show for TaggedBlocks with fn output(self, logger) {
  if self.trailing.length() > 0 {
    logger.write_string(
      "\{self.items.length()} tagged block(s), \{self.trailing.length()} trailing byte(s)",
    )
  } else {
    logger.write_string("\{self.items.length()} tagged block(s)")
  }
}
