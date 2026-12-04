///|
/// Layer and Mask Information 分区的内容。
///
/// 外层长度字段已由 `SectionLayout` 读掉，这里接收的是分区**内容**：
///
/// ```text
/// Layer Info（自带长度字段）
/// 全局图层蒙版信息（可选，4 字节长度 + 数据）
/// 附加信息块（直到分区末尾）
/// ```
///
/// 全局蒙版块可能被整个省略。判断方法不是看长度是否为零，而是先窥探
/// 下一个 4 字节：`8BIM` / `8B64` 说明已经是附加信息块，没有蒙版。
pub struct LayerAndMask {
  layer_info : LayerInfo
  global_mask : GlobalLayerMaskInfo
  additional_blocks : TaggedBlocks
  from_layer_tag : Bool
}

///|
/// 解析 Layer and Mask 分区内容。
///
/// `base_offset` 是该内容在文件中的起始偏移，只用于错误定位。
pub fn LayerAndMask::parse(
  data : Bytes,
  is_psb : Bool,
  base_offset : Int64,
) -> Result[LayerAndMask, @error.PsdError] {
  if data.length() == 0 {
    return Ok(LayerAndMask::empty())
  }
  let cur = @io.Reader::new(data)
  let layer_info = match parse_layer_info_from(cur, is_psb, base_offset) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  // 全局蒙版：下 4 字节不是签名时才存在。
  let mut global_mask = GlobalLayerMaskInfo::empty()
  if cur.remaining() >= 4 {
    let pos = cur.position()
    let marker = match cur.read_bytes(4) {
      None => b""
      Some(b) => b
    }
    let _ = cur.seek(pos)
    let has_marker = marker == @spec.signature_resource ||
      marker == @spec.signature_resource_psb
    if !has_marker {
      let len = match cur.read_u32_be() {
        None => return Err(eof_at(cur, base_offset, 4))
        Some(v) => v
      }
      if len < 0 || len > cur.remaining().to_int64() || len > 0x7FFFFFFFL {
        return Err(
          @error.PsdError::TruncatedSection(
            "Global layer mask info",
            len,
            cur.remaining().to_int64(),
          ),
        )
      }
      let body = match cur.read_bytes(len.to_int()) {
        None => return Err(eof_at(cur, base_offset, len.to_int()))
        Some(b) => b
      }
      global_mask = GlobalLayerMaskInfo::parse(body)
    }
  }
  let rest_start = cur.position().to_int64()
  let rest = cur.rest()
  let additional_blocks = match
    TaggedBlocks::parse(rest, is_psb, base_offset + rest_start) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  // 16/32 位文档可能把图层数据放进 Lr16 / Lr32，而主 Layer Info 为空。
  let mut effective = layer_info
  let mut from_tag = false
  if effective.count() == 0 {
    match find_layer_info_block(additional_blocks) {
      Some(block) => {
        let embedded = match
          LayerInfo::parse_body(block.data(), is_psb, block.data_offset()) {
          Err(e) => return Err(e)
          Ok(v) => v
        }
        effective = embedded
        from_tag = true
      }
      None => ()
    }
  }
  Ok({
    layer_info: effective,
    global_mask,
    additional_blocks,
    from_layer_tag: from_tag,
  })
}

///|
/// 空分区（没有图层也没有蒙版）。
pub fn LayerAndMask::empty() -> LayerAndMask {
  {
    layer_info: LayerInfo::empty(),
    global_mask: GlobalLayerMaskInfo::empty(),
    additional_blocks: TaggedBlocks::empty(),
    from_layer_tag: false,
  }
}

///|
/// 在附加信息块里找 16/32 位文档的图层信息。
fn find_layer_info_block(blocks : TaggedBlocks) -> TaggedBlock? {
  for block in blocks.items() {
    if block.key() == @spec.tag_layer_16 || block.key() == @spec.tag_layer_32 {
      return Some(block)
    }
  }
  None
}

///|
/// 图层信息（可能是从 `Lr16` / `Lr32` 里恢复的）。
pub fn LayerAndMask::layer_info(self : LayerAndMask) -> LayerInfo {
  self.layer_info
}

///|
/// 全局图层蒙版。
pub fn LayerAndMask::global_mask(self : LayerAndMask) -> GlobalLayerMaskInfo {
  self.global_mask
}

///|
/// 分区级的附加信息块。
pub fn LayerAndMask::additional_blocks(self : LayerAndMask) -> TaggedBlocks {
  self.additional_blocks
}

///|
/// 图层信息是否来自 `Lr16` / `Lr32` 块（16/32 位文档）。
pub fn LayerAndMask::is_from_layer_tag(self : LayerAndMask) -> Bool {
  self.from_layer_tag
}

///|
/// 图层数。
pub fn LayerAndMask::layer_count(self : LayerAndMask) -> Int32 {
  self.layer_info.count()
}

///|
/// 合并透明数据块的 tag（`Mtrn` / `Mt16` / `Mt32`），没有则返回 `None`。
pub fn LayerAndMask::merged_transparency_tag(self : LayerAndMask) -> String? {
  let keys : Array[String] = [
    @spec.tag_merged_transparency, @spec.tag_merged_transparency_16, @spec.tag_merged_transparency_32,
  ]
  for key in keys {
    if self.additional_blocks.has(key) {
      return Some(key)
    }
  }
  None
}

///|
/// 是否携带合并透明信息：负图层计数，或存在 `Mtrn` / `Mt16` / `Mt32` 块。
pub fn LayerAndMask::has_merged_transparency(self : LayerAndMask) -> Bool {
  if self.layer_info.has_transparency_merged() {
    return true
  }
  match self.merged_transparency_tag() {
    Some(_) => true
    None => false
  }
}

///|
/// 手写 Show。
pub impl Show for LayerAndMask with fn output(self, logger) {
  let source = if self.from_layer_tag { ", from Lr16/Lr32" } else { "" }
  logger.write_string(
    "\{self.layer_info.count()} layer(s), global mask \{self.global_mask.describe()}, \{self.additional_blocks.count()} tagged block(s)\{source}",
  )
}
