///|
/// 最小 PNG 编码器：8 位灰度与 8 位 RGBA。
///
/// 只做「把解码后的通道落成一张能双击打开的图」这一件事，因此不实现
/// 交错、调色板、16 位与 alpha 预乘。压缩交给核心库 zlib（与 PSD 的
/// ZIP 通道共用同一条路径）。
///
/// PNG 结构：签名 + IHDR + IDAT + IEND，每个块都带 CRC32。

///|
/// PNG 文件签名。
let png_signature : Bytes = b"\x89\x50\x4E\x47\x0D\x0A\x1A\x0A"

///|
/// 图像宽度上限，防止 `宽 × 高` 溢出 `Int32`。
let max_dimension : Int32 = 100_000

///|
/// 编码 8 位 RGBA（颜色类型 6）。`rgba` 长度必须为 `宽 × 高 × 4`。
pub fn encode_rgba8(
  width : Int32,
  height : Int32,
  rgba : Bytes,
) -> Result[Bytes, @error.PsdError] {
  let expected = check_dimensions(width, height, 4)
  match expected {
    Err(e) => return Err(e)
    Ok(size) =>
      if rgba.length().to_int64() != size {
        return Err(
          @error.PsdError::InvalidValue(
            "png rgba length",
            rgba.length().to_int64(),
          ),
        )
      }
  }
  encode(width, height, 6, rgba)
}

///|
/// 编码 8 位灰度（颜色类型 0）。`gray` 长度必须为 `宽 × 高`。
pub fn encode_gray8(
  width : Int32,
  height : Int32,
  gray : Bytes,
) -> Result[Bytes, @error.PsdError] {
  let expected = check_dimensions(width, height, 1)
  match expected {
    Err(e) => return Err(e)
    Ok(size) =>
      if gray.length().to_int64() != size {
        return Err(
          @error.PsdError::InvalidValue(
            "png gray length",
            gray.length().to_int64(),
          ),
        )
      }
  }
  encode(width, height, 0, gray)
}

///|
/// 校验尺寸与每像素字节数，返回应有的数据长度（Int64）。
fn check_dimensions(
  width : Int32,
  height : Int32,
  channels : Int32,
) -> Result[Int64, @error.PsdError] {
  if width <= 0 || height <= 0 {
    return Err(@error.PsdError::InvalidValue("png size", width.to_int64()))
  }
  if width > max_dimension || height > max_dimension {
    return Err(@error.PsdError::InvalidValue("png size", height.to_int64()))
  }
  Ok(width.to_int64() * height.to_int64() * channels.to_int64())
}

///|
/// 拼出完整的 PNG 文件。`color_type` 为 0（灰度）或 6（RGBA）。
fn encode(
  width : Int32,
  height : Int32,
  color_type : Int32,
  pixels : Bytes,
) -> Result[Bytes, @error.PsdError] {
  let samples = if color_type == 6 { 4 } else { 1 }
  let row = width * samples
  let raw = @io.Writer::new()
  for y in 0..<height {
    raw.write_u8(0)
    raw.write_bytes(pixels[y * row:(y + 1) * row].to_owned())
  }
  let compressed = @zlib.compress(raw.to_bytes())
  let out = @io.Writer::new()
  out.write_bytes(png_signature)
  let ihdr = @io.Writer::new()
  ihdr.write_u32_be_i32(width)
  ihdr.write_u32_be_i32(height)
  ihdr.write_u8(8)
  ihdr.write_u8(color_type)
  ihdr.write_u8(0)
  ihdr.write_u8(0)
  ihdr.write_u8(0)
  write_chunk(out, "IHDR", ihdr.to_bytes())
  write_chunk(out, "IDAT", compressed)
  write_chunk(out, "IEND", b"")
  Ok(out.to_bytes())
}

///|
/// 写一个 PNG 块：长度 + 类型 + 数据 + CRC32（覆盖类型与数据）。
fn write_chunk(w : @io.Writer, kind : String, data : Bytes) -> Unit {
  w.write_u32_be_i32(data.length())
  let body = @io.Writer::new()
  let kind_bytes = @io.string_to_latin1(kind)
  body.write_bytes(kind_bytes)
  body.write_bytes(data)
  w.write_bytes(kind_bytes)
  w.write_bytes(data)
  w.write_u32_be(crc32(body.to_bytes()))
}

///|
/// 标准 CRC32（多项式 0xEDB88320）。
fn crc32(data : Bytes) -> Int64 {
  let mut crc = 0xFFFFFFFFL
  for i in 0..<data.length() {
    crc = crc ^ (data[i].to_int() & 0xFF).to_int64()
    for _ in 0..<8 {
      if (crc & 1L) != 0L {
        crc = (crc >> 1) ^ 0xEDB88320L
      } else {
        crc = crc >> 1
      }
    }
  }
  crc ^ 0xFFFFFFFFL
}
