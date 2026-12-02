///|
/// `color` 包单元测试。
///
/// 重点是那个反直觉的结论：**色彩模式数据不一定就是调色板**。
/// 实测 `32bit.psd` 是 RGB 模式却有 74 字节数据，所以「长度对不上就透传」
/// 必须是显式行为，而不是顺手解析成别的东西。

///|
/// 造 768 字节调色板：第 i 项的 R/G/B 分别是 `3i`、`3i+1`、`3i+2` 的低 8 位。
fn indexed_palette_bytes() -> Bytes {
  let w = @io.Writer::new()
  for i in 0..<768 {
    w.write_u8(i)
  }
  w.to_bytes()
}

///|
test "empty_color_mode_data" {
  let cm = @color.ColorModeData::empty()
  inspect(cm.is_empty(), content="true")
  inspect(cm.length(), content="0")
  inspect(cm.is_indexed_palette(), content="false")
  inspect("\{cm}", content="empty")
  match cm.palette() {
    None => inspect(true, content="true")
    Some(_) => inspect(false, content="true")
  }
}

///|
/// 768 字节 → 256 色，顺序 R、G、B。
test "indexed_palette" {
  let cm = @color.ColorModeData::parse(indexed_palette_bytes())
  inspect(cm.is_indexed_palette(), content="true")
  inspect("\{cm}", content="indexed palette, 256 colors")
  match cm.palette() {
    None => abort("expected a palette")
    Some(p) => {
      inspect(p.length(), content="256")
      inspect(p[0], content="#000102")
      inspect(p[1], content="#030405")
      // 第 255 项：765 / 766 / 767 取低 8 位 → 253 / 254 / 255
      inspect(p[255], content="#fdfeff")
    }
  }
}

///|
/// 实测 `32bit.psd` 的色彩模式数据：74 字节，以 `hdrt` 开头。
///
/// 这是 Photoshop 的版本化描述符，不是规范描述的双色参数。
/// 长度不是 768，所以既不能当调色板，也不去猜它是双色设置——原样保留。
test "opaque_74_byte_color_mode_data" {
  let raw : Bytes = b"\x68\x64\x72\x74\x00\x00\x00\x03\x3f\x00\x00\x00\x00\x00\x00\x02\x00\x00\x00\x08\x00\x44\x00\x65\x00\x66\x00\x61\x00\x75\x00\x6c\x00\x74\x00\x00\x00\x02\x00\x02\x00\x00\x00\x00\x00\xff\x00\xff\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x41\x80\x00\x00\x00\x00\x00\x01\x00\x00\x00\x00\x3f\x80\x00\x00"
  let cm = @color.ColorModeData::parse(raw)
  inspect(cm.length(), content="74")
  inspect(cm.is_empty(), content="false")
  inspect(cm.is_indexed_palette(), content="false")
  inspect("\{cm}", content="74 opaque byte(s)")
  match cm.palette() {
    None => inspect(true, content="true")
    Some(_) => inspect(false, content="true")
  }
  // 透传的关键：原始字节一个都不能少
  inspect(cm.raw() == raw, content="true")
}

///|
/// 长度是 768 的倍数但不是 768 时也不当调色板——
/// 规范只定义了 256 色一种，没有多调色板的概念。
test "unsupported_palette_length" {
  let w = @io.Writer::new()
  for _ in 0..<1536 {
    w.write_u8(0)
  }
  let cm = @color.ColorModeData::parse(w.to_bytes())
  inspect(cm.is_indexed_palette(), content="false")
  match cm.palette() {
    None => inspect(true, content="true")
    Some(_) => inspect(false, content="true")
  }
}

///|
/// 颜色转十六进制。
test "rgb_color_hex" {
  inspect(@color.RgbColor::new(0, 0, 0), content="#000000")
  inspect(@color.RgbColor::new(255, 255, 255), content="#ffffff")
  inspect(@color.RgbColor::new(18, 52, 86), content="#123456")
  // 超过 0xFF 的取值按低 8 位处理
  inspect(@color.RgbColor::new(300, 0, 0), content="#2c0000")
}
