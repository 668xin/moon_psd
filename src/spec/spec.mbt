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
