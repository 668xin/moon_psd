///|
/// PSD / PSB 格式常量层。
///
/// 这一层只放大端整数常量、签名、枚举，不放任何逻辑，
/// 也不依赖同项目内的其他包，是整个依赖图的叶子。
///
/// 参考：Adobe *Photoshop File Format Specification*。

///|
/// PSD 文件签名（4 字节 ASCII）。
pub let signature_psd : Bytes = b"8BPS"

///|
/// 附加信息块 / 图像资源块的通用签名。
pub let signature_resource : Bytes = b"8BIM"

///|
/// PSB（大文档）使用的资源块签名。
pub let signature_resource_psb : Bytes = b"8B64"

///|
/// 文件头固定长度：
/// 签名(4) + 版本(2) + 保留(6) + 通道数(2) + 高度(4) + 宽度(4) + 位深(2) + 色彩模式(2)。
pub let header_size : Int32 = 26

///|
/// 图像资源块（Image Resources）中本项目显式支持的资源 ID。
///
/// 未列出的 ID 不做解析，但会被完整保留以保证写盘往返不丢数据。
pub let res_resolution_info : Int32 = 1005

///|
/// Alpha 通道名列表（一串 Pascal 字符串）。
pub let res_alpha_channel_names : Int32 = 1006

///|
/// 旧版（Photoshop 4.0）缩略图。
pub let res_thumbnail_legacy : Int32 = 1033

///|
/// 缩略图（Photoshop 5.0 起）。
pub let res_thumbnail : Int32 = 1036

///|
/// ICC 色彩配置文件，内容是不透明的色彩管理数据。
pub let res_icc_profile : Int32 = 1039

///|
/// 切片信息，结构复杂度高，按不透明字节保留。
pub let res_slices : Int32 = 1050

///|
/// 版本信息：写入方与读取方的宿主程序名。
pub let res_version_info : Int32 = 1057

///|
/// XMP 元数据（XML 文本）。
pub let res_xmp_metadata : Int32 = 1060

///|
/// 分区名。用于错误信息，避免上层重复写字面量。
pub let section_color_mode : String = "Color Mode Data"

///|
/// 分区名。
pub let section_image_resources : String = "Image Resources"

///|
/// 分区名。
pub let section_layer_and_mask : String = "Layer and Mask Information"

///|
/// 分区名。
pub let section_image_data : String = "Image Data"

///|
/// 通道数据的压缩方式。
///
/// 对应文件内 2 字节的 compression 字段。
#derive(Debug, Eq)
pub(all) enum Compression {
  /// 原始数据，无压缩。
  Raw
  /// PackBits 行程编码，按「通道 × 行」组织。
  Rle
  /// ZIP 无预测。
  Zip
  /// ZIP 带预测（按行做 delta）。
  ZipPrediction
}

///|
/// 从文件内的 compression 字段值构造枚举。未知值归为 `Raw`。
pub fn Compression::from_int(value : Int32) -> Compression {
  match value {
    0 => Raw
    1 => Rle
    2 => Zip
    3 => ZipPrediction
    _ => Raw
  }
}

///|
/// 手写 Show：1.0 RC 下 `inspect()` 依赖 Show，而 `derive(Show)` 已废弃。
pub impl Show for Compression with fn output(self, logger) {
  logger.write_string(
    match self {
      Raw => "Raw"
      Rle => "Rle"
      Zip => "Zip"
      ZipPrediction => "ZipPrediction"
    },
  )
}

///|
/// 通道位深。
#derive(Debug, Eq)
pub(all) enum Depth {
  /// 1 位位图。
  Bit1
  /// 8 位（默认）。
  Bit8
  /// 16 位。
  Bit16
  /// 32 位浮点。
  Bit32
}

///|
/// 从文件头 depth 字段构造枚举。未知值归为 `Bit8`。
///
/// 这条路径是**宽松**的：解析器在调用它之前应该先用 `Depth::is_valid`
/// 判定原始值，否则非法位深会被静默纠正成 8 位，无法定位到原始错误。
pub fn Depth::from_int(value : Int32) -> Depth {
  match value {
    1 => Bit1
    8 => Bit8
    16 => Bit16
    32 => Bit32
    _ => Bit8
  }
}

///|
/// 该整数是否为规范允许的位深取值。
pub fn Depth::is_valid(value : Int32) -> Bool {
  match value {
    1 | 8 | 16 | 32 => true
    _ => false
  }
}

///|
/// 回到文件头 depth 字段的原始数值。
pub fn Depth::to_int(self : Depth) -> Int32 {
  match self {
    Bit1 => 1
    Bit8 => 8
    Bit16 => 16
    Bit32 => 32
  }
}

///|
/// `pub impl Show for Depth`。
pub impl Show for Depth with fn output(self, logger) {
  logger.write_string(
    match self {
      Bit1 => "Bit1"
      Bit8 => "Bit8"
      Bit16 => "Bit16"
      Bit32 => "Bit32"
    },
  )
}

///|
/// 色彩模式（文件头最后一个字段）。
#derive(Debug, Eq)
pub(all) enum ColorMode {
  Bitmap
  Grayscale
  Indexed
  Rgb
  Cmyk
  Multichannel
  Duotone
  Lab
  /// 规范中的保留值。
  Reserved
}

///|
/// 从文件头 color mode 字段构造枚举。
///
/// 与 `Depth::from_int` 一样是宽松映射；解析器应先用 `ColorMode::is_valid` 校验。
pub fn ColorMode::from_int(value : Int32) -> ColorMode {
  match value {
    0 => Bitmap
    1 => Grayscale
    2 => Indexed
    3 => Rgb
    4 => Cmyk
    7 => Multichannel
    8 => Duotone
    9 => Lab
    _ => Reserved
  }
}

///|
/// 该整数是否为规范定义的色彩模式。
///
/// 5 与 6 是保留值，不算有效；这样解析器才能把「读到 5」和「读到 3」区分开。
pub fn ColorMode::is_valid(value : Int32) -> Bool {
  match value {
    0 | 1 | 2 | 3 | 4 | 7 | 8 | 9 => true
    _ => false
  }
}

///|
/// 回到文件头 color mode 字段的原始数值。
pub fn ColorMode::to_int(self : ColorMode) -> Int32 {
  match self {
    Bitmap => 0
    Grayscale => 1
    Indexed => 2
    Rgb => 3
    Cmyk => 4
    Multichannel => 7
    Duotone => 8
    Lab => 9
    Reserved => 5
  }
}

///|
/// `pub impl Show for ColorMode`。
pub impl Show for ColorMode with fn output(self, logger) {
  logger.write_string(
    match self {
      Bitmap => "Bitmap"
      Grayscale => "Grayscale"
      Indexed => "Indexed"
      Rgb => "Rgb"
      Cmyk => "Cmyk"
      Multichannel => "Multichannel"
      Duotone => "Duotone"
      Lab => "Lab"
      Reserved => "Reserved"
    },
  )
}

///|
/// 按色彩模式返回通道数（不含 Alpha）。用于校验文件头的通道数字段。
pub fn ColorMode::base_channels(self : ColorMode) -> Int32 {
  match self {
    Bitmap | Grayscale | Indexed | Duotone => 1
    Rgb | Lab => 3
    Cmyk => 4
    Multichannel | Reserved => 0
  }
}

///|
/// 该色彩模式每个像素是否使用 8 位整数通道（位深为 8 时的常规情形）。
pub fn ColorMode::is_integer_8bit(self : ColorMode) -> Bool {
  match self {
    Bitmap | Grayscale | Indexed | Rgb | Cmyk | Duotone | Lab => true
    Multichannel | Reserved => false
  }
}

///|
/// 图层通道 ID：红、绿、蓝（灰度/索引模式下只有 0）。
pub let channel_id_red : Int32 = 0

///|
/// 图层通道 ID：绿。
pub let channel_id_green : Int32 = 1

///|
/// 图层通道 ID：蓝。
pub let channel_id_blue : Int32 = 2

///|
/// 图层通道 ID：透明蒙版。
pub let channel_id_transparency : Int32 = -1

///|
/// 图层通道 ID：用户提供的图层蒙版。
pub let channel_id_user_mask : Int32 = -2

///|
/// 图层通道 ID：真实用户蒙版（同时存在用户蒙版与矢量蒙版时）。
pub let channel_id_real_mask : Int32 = -3

///|
/// `lsct` 分区类型：普通图层（不参与分组）。
pub let section_divider_other : Int32 = 0

///|
/// `lsct` 分区类型：展开的图层组头（组的**结束**标记）。
pub let section_divider_open_folder : Int32 = 1

///|
/// `lsct` 分区类型：折叠的图层组头（组的**结束**标记）。
pub let section_divider_closed_folder : Int32 = 2

///|
/// `lsct` 分区类型：组边界标记（组的**开始**标记）。
///
/// 文件里的图层记录是自下而上排列的：组边界在组的底部，
/// 组头（1 / 2）在组的顶部。树构建必须先见到 3 才允许见到 1 / 2。
pub let section_divider_bounding : Int32 = 3

///|
/// 图层蒙版标志位：蒙版位置相对于图层。
pub let mask_flag_relative : Int32 = 0x01

///|
/// 图层蒙版标志位：蒙版被禁用。
pub let mask_flag_disabled : Int32 = 0x02

///|
/// 图层蒙版标志位：蒙版反相。
pub let mask_flag_inverted : Int32 = 0x04

///|
/// 图层蒙版标志位：蒙版来自渲染的其他数据。
pub let mask_flag_from_rendering : Int32 = 0x08

///|
/// 图层蒙版标志位：带蒙版参数块（额外 1 字节位掩码与可选字段）。
///
/// 真实用户蒙版头不由标志位决定，而由图层是否带 `-3` 通道决定。
pub let mask_flag_parameters_applied : Int32 = 0x10

///|
/// 附加信息块 tag：Unicode 图层名。
pub let tag_unicode_name : String = "luni"

///|
/// 附加信息块 tag：分区（图层组）标记。
pub let tag_section_divider : String = "lsct"

///|
/// 附加信息块 tag：图层 ID。
pub let tag_layer_id : String = "lyid"

///|
/// 16 位文档的图层信息块。部分 Photoshop 版本会把图层数据放在这里，
/// 而 Layer Info 分区本身为空。
pub let tag_layer_16 : String = "Lr16"

///|
/// 32 位文档的图层信息块。
pub let tag_layer_32 : String = "Lr32"

///|
/// 附加信息块 tag：图层名来源（4 字符 ASCII）。
pub let tag_layer_name_source : String = "lnsr"

///|
/// 附加信息块 tag：混合剪贴元素。
pub let tag_blend_clipped : String = "clbl"

///|
/// 附加信息块 tag：混合内部元素。
pub let tag_blend_interior : String = "infx"

///|
/// 附加信息块 tag：挖空设置。
pub let tag_knockout : String = "knko"

///|
/// 附加信息块 tag：图层保护标志。
pub let tag_protected_flags : String = "lspf"

///|
/// 附加信息块 tag：图层颜色（4 个 u16）。
pub let tag_layer_color : String = "lclr"

///|
/// 附加信息块 tag：效果参考点（2 个 i32）。
pub let tag_reference_point : String = "fxrp"

///|
/// 附加信息块 tag：矢量蒙版。
pub let tag_vector_mask : String = "vmsk"

///|
/// 附加信息块 tag：矢量描边内容。
pub let tag_vector_stroke : String = "vscg"

///|
/// 附加信息块 tag：文字图层引擎数据。
pub let tag_type_tool : String = "TySh"

///|
/// 附加信息块 tag：嵌套分区标记。
pub let tag_section_divider_nested : String = "lsdk"

///|
/// 附加信息块 tag：图层效果参数（描述符，不参与渲染）。
pub let tag_layer_effects : String = "lfx2"

///|
/// 附加信息块 tag：8 位文档的合并透明数据。
pub let tag_merged_transparency : String = "Mtrn"

///|
/// 附加信息块 tag：16 位文档的合并透明数据。
pub let tag_merged_transparency_16 : String = "Mt16"

///|
/// 附加信息块 tag：32 位文档的合并透明数据。
pub let tag_merged_transparency_32 : String = "Mt32"

///|
/// 像素级混合模式。
///
/// 键名来自 Photoshop 文件格式规范；**尾部空格是键的一部分**
/// （`mul ` / `div ` / `hue ` / `sat ` / `lum `），少一个空格就会匹配失败。
/// `PassThrough` 只用于图层组，普通图层的该键是非法值。
#derive(Debug, Eq)
pub(all) enum BlendMode {
  PassThrough
  Normal
  Dissolve
  Darken
  Multiply
  ColorBurn
  LinearBurn
  DarkerColor
  Lighten
  Screen
  ColorDodge
  LinearDodge
  LighterColor
  Overlay
  SoftLight
  HardLight
  VividLight
  LinearLight
  PinLight
  HardMix
  Difference
  Exclusion
  Subtract
  Divide
  Hue
  Saturation
  Color
  Luminosity
}

///|
/// 从 4 字符键构造混合模式。未知键归为 `Normal`（与 `Compression::from_int`
/// 同样是宽松映射，解析器需要区分时应先用 `BlendMode::is_valid_key`）。
pub fn BlendMode::from_key(key : String) -> BlendMode {
  match key {
    "pass" => PassThrough
    "norm" => Normal
    "diss" => Dissolve
    "dark" => Darken
    "mul " => Multiply
    "idiv" => ColorBurn
    "lbrn" => LinearBurn
    "dkCl" => DarkerColor
    "lite" => Lighten
    "scrn" => Screen
    "div " => ColorDodge
    "lddg" => LinearDodge
    "lgCl" => LighterColor
    "over" => Overlay
    "sLit" => SoftLight
    "hLit" => HardLight
    "vLit" => VividLight
    "lLit" => LinearLight
    "pLit" => PinLight
    "hMix" => HardMix
    "diff" => Difference
    "smud" => Exclusion
    "fsub" => Subtract
    "fdiv" => Divide
    "hue " => Hue
    "sat " => Saturation
    "colr" => Color
    "lum " => Luminosity
    _ => Normal
  }
}

///|
/// 该键是否为规范定义的混合模式。
///
/// 用「映射后再回写」判断，避免和 `from_key` 维护两份键表：
/// 未知键会被映射成 `Normal`，回写得到 `norm`，与原键不相等。
pub fn BlendMode::is_valid_key(key : String) -> Bool {
  BlendMode::from_key(key).key() == key
}

///|
/// 回到 4 字符键。
pub fn BlendMode::key(self : BlendMode) -> String {
  match self {
    PassThrough => "pass"
    Normal => "norm"
    Dissolve => "diss"
    Darken => "dark"
    Multiply => "mul "
    ColorBurn => "idiv"
    LinearBurn => "lbrn"
    DarkerColor => "dkCl"
    Lighten => "lite"
    Screen => "scrn"
    ColorDodge => "div "
    LinearDodge => "lddg"
    LighterColor => "lgCl"
    Overlay => "over"
    SoftLight => "sLit"
    HardLight => "hLit"
    VividLight => "vLit"
    LinearLight => "lLit"
    PinLight => "pLit"
    HardMix => "hMix"
    Difference => "diff"
    Exclusion => "smud"
    Subtract => "fsub"
    Divide => "fdiv"
    Hue => "hue "
    Saturation => "sat "
    Color => "colr"
    Luminosity => "lum "
  }
}

///|
/// 是否为图层组专用的穿透模式。
pub fn BlendMode::is_pass_through(self : BlendMode) -> Bool {
  match self {
    PassThrough => true
    _ => false
  }
}

///|
/// `pub impl Show for BlendMode`：直接输出 4 字符键。
pub impl Show for BlendMode with fn output(self, logger) {
  logger.write_string(self.key())
}

///|
/// PSB 下长度字段为 8 字节的附加信息块 tag 列表。
///
/// 规范只对这批 tag 加宽长度字段；其余 tag（包括 `luni` / `lsct` / `lyid`）
/// 在 PSB 下仍是 4 字节。把这批记错会让后续所有 tag 整体错位。
fn is_psb_long_tag(key : String) -> Bool {
  match key {
    "LMsk"
    | "Lr16"
    | "Lr32"
    | "Layr"
    | "Mt16"
    | "Mt32"
    | "Mtrn"
    | "Alph"
    | "FMsk"
    | "lnk2"
    | "lnk3"
    | "lnkE"
    | "FEid"
    | "FXid"
    | "FELS"
    | "pths"
    | "extd"
    | "extn"
    | "cinf"
    | "artd"
    | "PxSD" => true
    _ => false
  }
}

///|
/// 附加信息块长度字段的宽度：PSD 恒为 4；PSB 仅对特定 tag 为 8。
pub fn tagged_block_length_width(key : String, is_psb : Bool) -> Int32 {
  if is_psb && is_psb_long_tag(key) {
    8
  } else {
    4
  }
}
