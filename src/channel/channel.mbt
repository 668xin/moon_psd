///|
/// 单个通道数据的解码结果。
///
/// 通道在文件里的布局是：
///
/// ```text
/// 压缩方式(2) | 压缩数据
/// ```
///
/// RLE 的压缩数据前还有一张行长度表（PSD 每行 2 字节、PSB 每行 4 字节），
/// 表宽由文档版本决定；ZIP 的压缩数据是一条独立的完整 zlib 流。
/// 解码后的 `bytes` 一律是**未压缩、未预测**的原始样本，按行优先排列。
pub struct ChannelData {
  compression : @spec.Compression
  depth : @spec.Depth
  width : Int32
  height : Int32
  bytes : Bytes
}

///|
/// 每个样本占用的字节数。
///
/// 1 位位图返回 1：它按位打包，真实行宽要用 `row_bytes` 计算。
pub fn bytes_per_sample(depth : @spec.Depth) -> Int32 {
  match depth {
    @spec.Depth::Bit1 => 1
    @spec.Depth::Bit8 => 1
    @spec.Depth::Bit16 => 2
    @spec.Depth::Bit32 => 4
  }
}

///|
/// 一行未压缩数据占用的字节数。
///
/// 1 位位图按 `ceil(width / 8)` 打包，其余按 `width × 每样本字节`。
pub fn row_bytes(width : Int32, depth : @spec.Depth) -> Int32 {
  if width <= 0 {
    return 0
  }
  match depth {
    @spec.Depth::Bit1 => (width + 7) / 8
    _ => width * bytes_per_sample(depth)
  }
}

///|
/// 解码一段通道数据。
///
/// `data` 从 2 字节压缩方式开始；`width` / `height` 是该通道的矩形尺寸
/// （图层通道取图层矩形，蒙版通道取蒙版矩形）。`is_psb` 只影响 RLE 行长度表的宽度。
///
/// 尺寸为 0 的通道（如形状层）直接返回空数据，不去解压——真实文件里
/// 这类通道常常只写了 2 字节的压缩方式。
pub fn ChannelData::decode(
  data : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  is_psb : Bool,
) -> Result[ChannelData, @error.PsdError] {
  if width <= 0 || height <= 0 {
    // 真实文件里空图层常用 (0, 0, -1, 0) 之类的占位矩形，通道只写 2 字节
    // 压缩方式。这里按空数据处理，不当成损坏。
    if data.length() < 2 {
      return Err(@error.PsdError::UnexpectedEof(0, 2, data.length()))
    }
    let code = ((data[0].to_int() & 0xFF) << 8) | (data[1].to_int() & 0xFF)
    if code > 3 {
      return Err(
        @error.PsdError::InvalidValue("channel compression", code.to_int64()),
      )
    }
    return Ok({
      compression: @spec.Compression::from_int(code),
      depth,
      width,
      height,
      bytes: b"",
    })
  }
  let row = row_bytes(width, depth)
  let total = row.to_int64() * height.to_int64()
  if total > 0x7FFFFFFFL {
    return Err(
      @error.PsdError::Malformed(
        "channel: decoded size \{width}×\{height} exceeds 2 GiB",
      ),
    )
  }
  if data.length() < 2 {
    return Err(@error.PsdError::UnexpectedEof(0, 2, data.length()))
  }
  let code = ((data[0].to_int() & 0xFF) << 8) | (data[1].to_int() & 0xFF)
  if code > 3 {
    return Err(
      @error.PsdError::InvalidValue("channel compression", code.to_int64()),
    )
  }
  let compression = @spec.Compression::from_int(code)
  if total == 0 {
    return Ok({ compression, depth, width, height, bytes: b"", })
  }
  let expected = total.to_int()
  let body = data[2:].to_owned()
  let decoded = match compression {
    @spec.Compression::Raw => decode_raw(body, expected)
    @spec.Compression::Rle => decode_rle(body, height, row, is_psb)
    @spec.Compression::Zip =>
      decode_zip(body, expected, width, height, depth, false)
    @spec.Compression::ZipPrediction =>
      decode_zip(body, expected, width, height, depth, true)
  }
  match decoded {
    Err(e) => Err(e)
    Ok(bytes) => Ok({ compression, depth, width, height, bytes, })
  }
}

///|
/// Raw：数据原样，长度不足时按截断处理。
fn decode_raw(body : Bytes, expected : Int32) -> Result[Bytes, @error.PsdError] {
  if body.length() < expected {
    return Err(
      @error.PsdError::TruncatedSection(
        "Channel image data",
        expected.to_int64(),
        body.length().to_int64(),
      ),
    )
  }
  Ok(body[0:expected].to_owned())
}

///|
/// RLE：先读行长度表，再逐行做 PackBits 解码。
fn decode_rle(
  body : Bytes,
  rows : Int32,
  row_size : Int32,
  is_psb : Bool,
) -> Result[Bytes, @error.PsdError] {
  let width = if is_psb { 4 } else { 2 }
  let table_len = rows.to_int64() * width.to_int64()
  if table_len > body.length().to_int64() {
    return Err(
      @error.PsdError::UnexpectedEof(0, table_len.to_int(), body.length()),
    )
  }
  let cur = @io.Reader::new(body)
  let lengths : Array[Int32] = []
  let mut declared = 0L
  for _ in 0..<rows {
    let value = if is_psb {
      match cur.read_u32_be() {
        None =>
          return Err(
            @error.PsdError::UnexpectedEof(
              cur.position(),
              width,
              cur.remaining(),
            ),
          )
        Some(v) => v
      }
    } else {
      match cur.read_u16_be() {
        None =>
          return Err(
            @error.PsdError::UnexpectedEof(
              cur.position(),
              width,
              cur.remaining(),
            ),
          )
        Some(v) => v.to_int64()
      }
    }
    if value < 0L || value > 0x7FFFFFFFL {
      return Err(
        @error.PsdError::Malformed(
          "channel RLE: row length \{value} is out of range",
        ),
      )
    }
    lengths.push(value.to_int())
    declared = declared + value
  }
  let available = body.length().to_int64() - table_len
  if declared > available {
    return Err(
      @error.PsdError::TruncatedSection("Channel RLE data", declared, available),
    )
  }
  let w = @io.Writer::new()
  let mut offset = table_len.to_int()
  for r in 0..<rows {
    let len = lengths[r]
    let decoded = match packbits_decode(body[offset:offset + len], row_size) {
      Err(e) => return Err(e)
      Ok(b) => b
    }
    w.write_bytes(decoded)
    offset = offset + len
  }
  Ok(w.to_bytes())
}

///|
/// 把原始样本封装成 Raw 通道（2 字节方式字段 + 原样数据）。
pub fn encode_raw(raw : Bytes) -> Bytes {
  let w = @io.Writer::new()
  w.write_u16_be(0)
  w.write_bytes(raw)
  w.to_bytes()
}

///|
/// 把原始样本编码成 RLE 通道。
///
/// 行长度表在 PSD 下每行 2 字节、PSB 下每行 4 字节。PSD 的单行压缩结果
/// 超过 65535 字节时无法写进 2 字节字段，直接报错而不是截断。
pub fn encode_rle(
  raw : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  is_psb : Bool,
) -> Result[Bytes, @error.PsdError] {
  let row = row_bytes(width, depth)
  let expected = row.to_int64() * height.to_int64()
  if expected != raw.length().to_int64() {
    return Err(
      @error.PsdError::Malformed(
        "channel RLE: raw length \{raw.length()} does not match \{width}×\{height} \{depth}",
      ),
    )
  }
  let rows : Array[Bytes] = []
  for r in 0..<height {
    let encoded = packbits_encode(raw[r * row:(r + 1) * row])
    if !is_psb && encoded.length() > 0xFFFF {
      return Err(
        @error.PsdError::InvalidValue(
          "RLE row length",
          encoded.length().to_int64(),
        ),
      )
    }
    rows.push(encoded)
  }
  let w = @io.Writer::new()
  w.write_u16_be(1)
  for r in 0..<height {
    if is_psb {
      w.write_u32_be_i32(rows[r].length())
    } else {
      w.write_u16_be(rows[r].length())
    }
  }
  for r in 0..<height {
    w.write_bytes(rows[r])
  }
  Ok(w.to_bytes())
}

///|
/// 按压缩方式编码原始样本。ZIP 与带预测的 ZIP 由 `encode_zip` 提供。
pub fn encode(
  raw : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  is_psb : Bool,
  compression : @spec.Compression,
) -> Result[Bytes, @error.PsdError] {
  match compression {
    @spec.Compression::Raw => Ok(encode_raw(raw))
    @spec.Compression::Rle => encode_rle(raw, width, height, depth, is_psb)
    @spec.Compression::Zip => Ok(encode_zip(raw, width, height, depth, false))
    @spec.Compression::ZipPrediction =>
      Ok(encode_zip(raw, width, height, depth, true))
  }
}

///|
/// 压缩方式。
pub fn ChannelData::compression(self : ChannelData) -> @spec.Compression {
  self.compression
}

///|
/// 位深。
pub fn ChannelData::depth(self : ChannelData) -> @spec.Depth {
  self.depth
}

///|
/// 通道宽度（列数）。
pub fn ChannelData::width(self : ChannelData) -> Int32 {
  self.width
}

///|
/// 通道高度（行数）。
pub fn ChannelData::height(self : ChannelData) -> Int32 {
  self.height
}

///|
/// 解码后的原始样本字节。
pub fn ChannelData::bytes(self : ChannelData) -> Bytes {
  self.bytes
}

///|
/// 一行原始样本的字节数。
pub fn ChannelData::row_bytes(self : ChannelData) -> Int32 {
  row_bytes(self.width, self.depth)
}

///|
/// 样本总数。
pub fn ChannelData::sample_count(self : ChannelData) -> Int64 {
  self.width.to_int64() * self.height.to_int64()
}

///|
/// 读取一个归一化样本。
///
/// - 1 位位图返回 0.0 / 1.0；
/// - 8 位返回 `值 / 255`，16 位返回 `值 / 65535`；
/// - 32 位按 IEEE 单精度浮点解释并原样返回（HDR 通道可以超出 [0, 1]）。
///
/// 越界返回 `None`。
pub fn ChannelData::sample_at(
  self : ChannelData,
  row : Int32,
  col : Int32,
) -> Double? {
  if row < 0 || row >= self.height || col < 0 || col >= self.width {
    return None
  }
  let base = row * self.row_bytes()
  match self.depth {
    @spec.Depth::Bit1 => {
      let byte = self.bytes[base + col / 8].to_int() & 0xFF
      let bit = (byte >> (7 - col % 8)) & 1
      Some(bit.to_double())
    }
    @spec.Depth::Bit8 =>
      Some((self.bytes[base + col].to_int() & 0xFF).to_double() / 255.0)
    @spec.Depth::Bit16 => {
      let idx = base + col * 2
      let value = ((self.bytes[idx].to_int() & 0xFF) << 8) |
        (self.bytes[idx + 1].to_int() & 0xFF)
      Some(value.to_double() / 65535.0)
    }
    @spec.Depth::Bit32 => {
      let idx = base + col * 4
      let bits = ((self.bytes[idx].to_int() & 0xFF) << 24) |
        ((self.bytes[idx + 1].to_int() & 0xFF) << 16) |
        ((self.bytes[idx + 2].to_int() & 0xFF) << 8) |
        (self.bytes[idx + 3].to_int() & 0xFF)
      let value = @float.Float::reinterpret_from_uint(
        bits.reinterpret_as_uint(),
      )
      Some(@float.Float::to_double(value))
    }
  }
}

///|
/// 一行摘要：`Rle 101×55 Bit8 5555 byte(s)`。
pub fn ChannelData::describe(self : ChannelData) -> String {
  "\{self.compression} \{self.width}×\{self.height} \{self.depth} \{self.bytes.length()} byte(s)"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for ChannelData with fn output(self, logger) {
  logger.write_string(self.describe())
}
