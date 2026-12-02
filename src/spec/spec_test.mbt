///|
/// `spec` 包单元测试：枚举映射、Show 输出、色彩模式通道数。

///|
test "compression_from_int" {
  inspect(@spec.Compression::from_int(0), content="Raw")
  inspect(@spec.Compression::from_int(1), content="Rle")
  inspect(@spec.Compression::from_int(2), content="Zip")
  inspect(@spec.Compression::from_int(3), content="ZipPrediction")
}

///|
test "compression_from_int_unknown_falls_back_to_raw" {
  inspect(@spec.Compression::from_int(4), content="Raw")
  inspect(@spec.Compression::from_int(-1), content="Raw")
  inspect(@spec.Compression::from_int(255), content="Raw")
}

///|
test "depth_roundtrip" {
  for v in [1, 8, 16, 32] {
    inspect(@spec.Depth::from_int(v).to_int(), content=v.to_string())
  }
}

///|
test "depth_from_int_unknown_falls_back_to_bit8" {
  inspect(@spec.Depth::from_int(0), content="Bit8")
  inspect(@spec.Depth::from_int(7), content="Bit8")
}

///|
test "color_mode_from_int" {
  inspect(@spec.ColorMode::from_int(0), content="Bitmap")
  inspect(@spec.ColorMode::from_int(1), content="Grayscale")
  inspect(@spec.ColorMode::from_int(2), content="Indexed")
  inspect(@spec.ColorMode::from_int(3), content="Rgb")
  inspect(@spec.ColorMode::from_int(4), content="Cmyk")
  inspect(@spec.ColorMode::from_int(7), content="Multichannel")
  inspect(@spec.ColorMode::from_int(8), content="Duotone")
  inspect(@spec.ColorMode::from_int(9), content="Lab")
}

///|
/// 色彩模式 5 与 6 在规范中是保留值，必须落进 Reserved 而不是被当成 Cmyk。
test "color_mode_reserved_values" {
  inspect(@spec.ColorMode::from_int(5), content="Reserved")
  inspect(@spec.ColorMode::from_int(6), content="Reserved")
  inspect(@spec.ColorMode::from_int(10), content="Reserved")
  inspect(@spec.ColorMode::from_int(99), content="Reserved")
}

///|
test "color_mode_base_channels" {
  inspect(@spec.ColorMode::Bitmap.base_channels(), content="1")
  inspect(@spec.ColorMode::Grayscale.base_channels(), content="1")
  inspect(@spec.ColorMode::Indexed.base_channels(), content="1")
  inspect(@spec.ColorMode::Duotone.base_channels(), content="1")
  inspect(@spec.ColorMode::Rgb.base_channels(), content="3")
  inspect(@spec.ColorMode::Lab.base_channels(), content="3")
  inspect(@spec.ColorMode::Cmyk.base_channels(), content="4")
}

///|
test "signature_constants" {
  inspect(@spec.signature_psd.length(), content="4")
  inspect(@spec.signature_resource.length(), content="4")
  inspect(@spec.signature_resource_psb.length(), content="4")
  inspect(@spec.header_size, content="26")
}

///|
/// 签名必须是 ASCII 的 `8BPS`（56 / 66 / 80 / 83）。
test "signature_psd_bytes" {
  inspect(@spec.signature_psd[0].to_int(), content="56")
  inspect(@spec.signature_psd[1].to_int(), content="66")
  inspect(@spec.signature_psd[2].to_int(), content="80")
  inspect(@spec.signature_psd[3].to_int(), content="83")
}
