///|
/// 附加信息块（tagged block）的语义分类。
///
/// 分类只影响展示与便捷访问，不影响解析：未知 tag 仍然原样保留，
/// 写盘往返不会丢数据。
#derive(Debug, Eq)
pub(all) enum TagKind {
  /// `luni`：Unicode 图层名。
  UnicodeName
  /// `lsct`：分区（图层组）标记。
  SectionDivider
  /// `lsdk`：嵌套分区标记。
  SectionDividerNested
  /// `lyid`：图层 ID。
  LayerId
  /// `lnsr`：图层名来源。
  LayerNameSource
  /// `clbl`：混合剪贴元素。
  BlendClipped
  /// `infx`：混合内部元素。
  BlendInterior
  /// `knko`：挖空设置。
  Knockout
  /// `lspf`：图层保护标志。
  ProtectionFlags
  /// `lclr`：图层颜色。
  LayerColor
  /// `fxrp`：效果参考点。
  ReferencePoint
  /// `vmsk`：矢量蒙版。
  VectorMask
  /// `vscg`：矢量描边内容。
  VectorStroke
  /// `TySh`：文字图层引擎数据。
  TypeTool
  /// `lfx2`：图层效果参数。
  LayerEffects
  /// `Lr16`：16 位文档的图层信息。
  Layer16
  /// `Lr32`：32 位文档的图层信息。
  Layer32
  /// 未识别的 tag。
  Unknown
}

///|
/// 按 4 字符 tag 分派类别。
pub fn TagKind::from_key(key : String) -> TagKind {
  match key {
    "luni" => UnicodeName
    "lsct" => SectionDivider
    "lsdk" => SectionDividerNested
    "lyid" => LayerId
    "lnsr" => LayerNameSource
    "clbl" => BlendClipped
    "infx" => BlendInterior
    "knko" => Knockout
    "lspf" => ProtectionFlags
    "lclr" => LayerColor
    "fxrp" => ReferencePoint
    "vmsk" => VectorMask
    "vscg" => VectorStroke
    "TySh" => TypeTool
    "lfx2" => LayerEffects
    "Lr16" => Layer16
    "Lr32" => Layer32
    _ => Unknown
  }
}

///|
/// 类别对应的规范 tag；`Unknown` 没有固定 tag。
pub fn TagKind::tag(self : TagKind) -> String {
  match self {
    UnicodeName => @spec.tag_unicode_name
    SectionDivider => @spec.tag_section_divider
    SectionDividerNested => @spec.tag_section_divider_nested
    LayerId => @spec.tag_layer_id
    LayerNameSource => @spec.tag_layer_name_source
    BlendClipped => @spec.tag_blend_clipped
    BlendInterior => @spec.tag_blend_interior
    Knockout => @spec.tag_knockout
    ProtectionFlags => @spec.tag_protected_flags
    LayerColor => @spec.tag_layer_color
    ReferencePoint => @spec.tag_reference_point
    VectorMask => @spec.tag_vector_mask
    VectorStroke => @spec.tag_vector_stroke
    TypeTool => @spec.tag_type_tool
    LayerEffects => @spec.tag_layer_effects
    Layer16 => @spec.tag_layer_16
    Layer32 => @spec.tag_layer_32
    Unknown => ""
  }
}

///|
/// 类别的可读名。
pub fn TagKind::label(self : TagKind) -> String {
  match self {
    UnicodeName => "unicode name"
    SectionDivider => "section divider"
    SectionDividerNested => "nested section divider"
    LayerId => "layer id"
    LayerNameSource => "layer name source"
    BlendClipped => "blend clipped"
    BlendInterior => "blend interior"
    Knockout => "knockout"
    ProtectionFlags => "protection flags"
    LayerColor => "layer color"
    ReferencePoint => "reference point"
    VectorMask => "vector mask"
    VectorStroke => "vector stroke"
    TypeTool => "type tool"
    LayerEffects => "layer effects"
    Layer16 => "16-bit layer info"
    Layer32 => "32-bit layer info"
    Unknown => "unknown"
  }
}

///|
/// 手写 Show：可读名。
pub impl Show for TagKind with fn output(self, logger) {
  logger.write_string(self.label())
}

///|
/// 该块的语义分类。
pub fn TaggedBlock::kind(self : TaggedBlock) -> TagKind {
  TagKind::from_key(self.key)
}

///|
/// `lfx2`：图层效果参数。只解析描述符，不渲染效果。
///
/// 数据布局是 8 字节头（外层版本号 u32 + 描述符版本号 u32）后接描述符，
/// 与只有 4 字节版本号的 `TySh` 描述符块不同，需要先跳过外层版本号。
///
/// 非 `lfx2` 块返回 `None`；描述符损坏时返回 `Some(Err(_))`。
pub fn TaggedBlock::effects(
  self : TaggedBlock,
) -> Result[@descriptor.DescriptorBlock, @error.PsdError]? {
  if self.key() != @spec.tag_layer_effects {
    return None
  }
  let cur = @io.Reader::new(self.data)
  if !cur.skip(4) {
    return Some(Err(@error.PsdError::Malformed("lfx2: 缺少外层版本号")))
  }
  Some(@descriptor.DescriptorBlock::read(cur))
}

///|
/// 把数据按 4 字节大端有符号整数解释。
pub fn TaggedBlock::as_i32(self : TaggedBlock) -> Int32? {
  if self.data.length() < 4 {
    return None
  }
  @io.Reader::new(self.data).read_i32_be()
}

///|
/// `lnsr`：图层名来源（4 字符 ASCII）。
pub fn TaggedBlock::name_source(self : TaggedBlock) -> String? {
  if self.data.length() < 4 {
    return None
  }
  match @io.Reader::new(self.data).read_bytes(4) {
    None => None
    Some(b) => Some(@io.latin1_to_string(b))
  }
}

///|
/// `clbl`：是否混合剪贴元素。
pub fn TaggedBlock::blend_clipped(self : TaggedBlock) -> Bool {
  match self.as_byte() {
    Some(v) => v != 0
    None => false
  }
}

///|
/// `infx`：是否混合内部元素。
pub fn TaggedBlock::blend_interior(self : TaggedBlock) -> Bool {
  match self.as_byte() {
    Some(v) => v != 0
    None => false
  }
}

///|
/// `knko`：是否挖空。
pub fn TaggedBlock::knockout(self : TaggedBlock) -> Bool {
  match self.as_byte() {
    Some(v) => v != 0
    None => false
  }
}

///|
/// `lspf`：图层保护标志位。
pub fn TaggedBlock::protection_flags(self : TaggedBlock) -> Int32? {
  self.as_u32()
}

///|
/// `lclr`：图层颜色（4 个 u16）。数据不足 8 字节返回 `None`。
pub fn TaggedBlock::layer_color(self : TaggedBlock) -> Array[Int32]? {
  if self.data.length() < 8 {
    return None
  }
  let cur = @io.Reader::new(self.data)
  let out : Array[Int32] = []
  for _ in 0..<4 {
    match cur.read_u16_be() {
      None => return None
      Some(v) => out.push(v)
    }
  }
  Some(out)
}

///|
/// `fxrp`：效果参考点（两个 i32）。数据不足 8 字节返回 `None`。
pub fn TaggedBlock::reference_point(self : TaggedBlock) -> (Int32, Int32)? {
  if self.data.length() < 8 {
    return None
  }
  let cur = @io.Reader::new(self.data)
  let x = match cur.read_i32_be() {
    None => return None
    Some(v) => v
  }
  let y = match cur.read_i32_be() {
    None => return None
    Some(v) => v
  }
  Some((x, y))
}

///|
/// `lsdk`：嵌套分区子类型。
pub fn TaggedBlock::layer_subtype(self : TaggedBlock) -> Int32? {
  self.as_u32()
}

///|
/// 按类别给出摘要。未知 tag 只报字节数。
fn tag_summary(block : TaggedBlock) -> String {
  match block.kind() {
    UnicodeName =>
      match block.as_unicode_string() {
        Some(name) => "luni \"\{name}\""
        None => "luni (\{block.data.length()} byte(s))"
      }
    SectionDivider =>
      match block.section_divider() {
        Some(kind) => "lsct \{section_kind_label(kind)}"
        None => "lsct (invalid)"
      }
    SectionDividerNested =>
      match block.layer_subtype() {
        Some(kind) => "lsdk \{section_kind_label(kind)}"
        None => "lsdk (invalid)"
      }
    LayerId =>
      match block.as_u32() {
        Some(id) => "lyid \{id}"
        None => "lyid (invalid)"
      }
    LayerNameSource =>
      match block.name_source() {
        Some(source) => "lnsr \"\{source}\""
        None => "lnsr (\{block.data.length()} byte(s))"
      }
    BlendClipped => "clbl \{block.blend_clipped()}"
    BlendInterior => "infx \{block.blend_interior()}"
    Knockout => "knko \{block.knockout()}"
    ProtectionFlags =>
      match block.protection_flags() {
        Some(flags) => "lspf \{flags}"
        None => "lspf (invalid)"
      }
    LayerColor =>
      match block.layer_color() {
        Some(values) => "lclr \{join_ints(values)}"
        None => "lclr (invalid)"
      }
    ReferencePoint =>
      match block.reference_point() {
        Some(point) => {
          let (x, y) = point
          "fxrp (\{x}, \{y})"
        }
        None => "fxrp (invalid)"
      }
    VectorMask => "vmsk (\{block.data.length()} byte(s))"
    VectorStroke => "vscg (\{block.data.length()} byte(s))"
    TypeTool => "TySh (\{block.data.length()} byte(s))"
    LayerEffects => "lfx2 (\{block.data.length()} byte(s))"
    Layer16 => "Lr16 (\{block.data.length()} byte(s))"
    Layer32 => "Lr32 (\{block.data.length()} byte(s))"
    Unknown => "\{block.key} (\{block.data.length()} byte(s))"
  }
}

///|
/// 用逗号拼接整数数组。
fn join_ints(values : Array[Int32]) -> String {
  let sb = StringBuilder()
  for i in 0..<values.length() {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(values[i].to_string())
  }
  sb.to_string()
}
