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
