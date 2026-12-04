///|
/// `channel` 包单元测试。
///
/// 仓库里没有 PSD 样本，所有夹具都是手工拼出的字节：压缩方式字段、
/// RLE 行长度表、PackBits 块头、位深打包方式都要能单独钉住。

///|
/// 拼接多段字节。
fn concat(parts : Array[Bytes]) -> Bytes {
  let w = @io.Writer::new()
  for p in parts {
    w.write_bytes(p)
  }
  w.to_bytes()
}

///|
/// 2 字节大端整数。
fn u16(v : Int32) -> Bytes {
  let w = @io.Writer::new()
  w.write_u16_be(v)
  w.to_bytes()
}

///|
/// 4 字节大端整数。
fn u32(v : Int32) -> Bytes {
  let w = @io.Writer::new()
  w.write_u32_be_i32(v)
  w.to_bytes()
}

///|
/// 手工拼一个 RLE 通道：压缩方式 + 行长度表 + 各行字节。
fn rle_channel(rows : Array[Bytes], is_psb : Bool) -> Bytes {
  let table = @io.Writer::new()
  for row in rows {
    if is_psb {
      table.write_u32_be_i32(row.length())
    } else {
      table.write_u16_be(row.length())
    }
  }
  concat([u16(1), table.to_bytes(), concat(rows)])
}

///|
/// 解码必须成功。
fn expect_ok(
  data : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  is_psb : Bool,
) -> @channel.ChannelData {
  match @channel.ChannelData::decode(data, width, height, depth, is_psb) {
    Ok(v) => v
    Err(e) => abort("expected a decodable channel, got: \{e}")
  }
}

///|
/// 解码必须失败，返回错误文案。
fn expect_error(
  data : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  is_psb : Bool,
) -> String {
  match @channel.ChannelData::decode(data, width, height, depth, is_psb) {
    Ok(_) => abort("expected an error, but decode succeeded")
    Err(e) => "\{e}"
  }
}

///|
/// Raw 通道：2 字节方式字段 + 原样数据。
test "raw_roundtrip" {
  let raw = b"\x01\x02\x03\x04"
  let encoded = @channel.encode_raw(raw)
  inspect(encoded.length(), content="6")
  let decoded = expect_ok(encoded, 2, 2, @spec.Depth::Bit8, false)
  inspect(decoded.compression(), content="Raw")
  inspect(decoded.depth(), content="Bit8")
  inspect(decoded.width(), content="2")
  inspect(decoded.height(), content="2")
  inspect(decoded.bytes() == raw, content="true")
  inspect(decoded.row_bytes(), content="2")
  inspect(decoded.sample_count(), content="4")
  inspect(decoded.sample_at(0, 1) == Some(2.0 / 255.0), content="true")
}

///|
/// Raw 数据不足：按截断报告需要量与可用量。
test "raw_truncated" {
  let message = expect_error(b"\x00\x00\x01", 1, 2, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="section Channel image data declares 2 byte(s) but only 1 remain",
  )
}

///|
/// 压缩方式字段只接受 0–3。
test "bad_compression_value" {
  let message = expect_error(b"\x00\x09", 1, 1, @spec.Depth::Bit8, false)
  inspect(message, content="invalid value for channel compression: 9")
}

///|
/// 连 2 字节压缩方式都不完整。
test "missing_compression_header" {
  let message = expect_error(b"\x00", 1, 1, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="unexpected end of data at offset 0: need 2 byte(s), 1 available",
  )
}

///|
/// 负尺寸在真实文件里是空图层的占位矩形（如 0×-1），按空通道处理。
test "negative_size_is_empty" {
  let decoded = expect_ok(b"\x00\x00", -1, 1, @spec.Depth::Bit8, false)
  inspect(decoded.bytes().length(), content="0")
  inspect(decoded.width(), content="-1")
}

///|
/// 尺寸为 0 的通道（形状层常见）只有 2 字节头部，不需要解压。
test "zero_size_channel_is_empty" {
  let decoded = expect_ok(b"\x00\x02", 0, 5, @spec.Depth::Bit8, false)
  inspect(decoded.compression(), content="Zip")
  inspect(decoded.bytes().length(), content="0")
  inspect(decoded.sample_count(), content="0")
}

///|
/// RLE 往返：4×3 的 8 位通道，含字面量与重复段。
test "rle_roundtrip_psd" {
  let raw = b"\x01\x02\x03\x03\x03\x03\x04\x05\x05\x06\x07\x08"
  let encoded = match @channel.encode_rle(raw, 4, 3, @spec.Depth::Bit8, false) {
    Err(e) => abort("encode failed: \{e}")
    Ok(v) => v
  }
  // 压缩方式 1，随后每行 2 字节长度。
  inspect(encoded[0] == b'\x00' && encoded[1] == b'\x01', content="true")
  let first_len = ((encoded[2].to_int() & 0xFF) << 8) |
    (encoded[3].to_int() & 0xFF)
  inspect(first_len > 0, content="true")
  let decoded = expect_ok(encoded, 4, 3, @spec.Depth::Bit8, false)
  inspect(decoded.compression(), content="Rle")
  inspect(decoded.bytes() == raw, content="true")
}

///|
/// PSB 的行长度表是 4 字节，与 PSD 必须区分。
test "rle_roundtrip_psb" {
  let raw = b"\x0A\x0A\x0A\x0B\x0C\x0C"
  let encoded = match @channel.encode_rle(raw, 3, 2, @spec.Depth::Bit8, true) {
    Err(e) => abort("encode failed: \{e}")
    Ok(v) => v
  }
  // 方法 2 字节 + 2 行 × 4 字节表。
  inspect(encoded.length() >= 10, content="true")
  let decoded = expect_ok(encoded, 3, 2, @spec.Depth::Bit8, true)
  inspect(decoded.bytes() == raw, content="true")
}

///|
/// RLE 行长度表本身不完整。
test "rle_truncated_table" {
  // 声明 2 行但只给了 3 字节表。
  let data = concat([u16(1), b"\x00\x00\x01"])
  let message = expect_error(data, 1, 2, @spec.Depth::Bit8, false)
  inspect(message.has_prefix("unexpected end of data"), content="true")
}

///|
/// 行长度之和超过剩余字节。
test "rle_row_sum_exceeds_data" {
  let data = concat([u16(1), u16(5), u16(5), b"\x00\x00"])
  let message = expect_error(data, 1, 2, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="section Channel RLE data declares 10 byte(s) but only 2 remain",
  )
}

///|
/// PackBits 字面量块超出该行应有长度。
test "rle_packbits_overflow" {
  // 行数据：字面量 6 字节，但 1×1 只需要 1 字节。
  let data = rle_channel([b"\x05\xAA\xBB\xCC\xDD\xEE\xFF"], false)
  let message = expect_error(data, 1, 1, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="malformed structure: PACKBITS: literal run overflows row (0 + 6 > 1)",
  )
}

///|
/// PackBits 的 128 是空操作，不应被当成重复块。
test "rle_packbits_noop_header" {
  let data = rle_channel([b"\x80\x00\x11"], false)
  let decoded = expect_ok(data, 1, 1, @spec.Depth::Bit8, false)
  inspect(decoded.bytes() == b"\x11", content="true")
}

///|
/// PackBits 重复块：`0xFD` 表示重复 4 次。
test "rle_packbits_repeat_run" {
  let data = rle_channel([b"\xFD\x07"], false)
  let decoded = expect_ok(data, 4, 1, @spec.Depth::Bit8, false)
  inspect(decoded.bytes() == b"\x07\x07\x07\x07", content="true")
}

///|
/// PackBits 重复块缺少值字节。
test "rle_packbits_missing_value" {
  let data = rle_channel([b"\xFD"], false)
  let message = expect_error(data, 4, 1, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="malformed structure: PACKBITS: repeat run is missing its value byte",
  )
}

///|
/// 行解出的字节数不足也报错。
test "rle_packbits_short_output" {
  // 字面量 1 字节，但该行需要 2 字节。
  let data = rle_channel([b"\x00\x11"], false)
  let message = expect_error(data, 2, 1, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="malformed structure: PACKBITS: decoded 1 byte(s), expected 2",
  )
}

///|
/// 编码端拒绝长度不匹配的原始数据。
test "encode_rle_length_mismatch" {
  let message = match
    @channel.encode_rle(b"\x01", 2, 1, @spec.Depth::Bit8, false) {
    Err(e) => "\{e}"
    Ok(_) => abort("expected a length mismatch error")
  }
  inspect(
    message,
    content="malformed structure: channel RLE: raw length 1 does not match 2×1 Bit8",
  )
}

///|
/// 16 位样本按大端归一化。
test "sample_at_bit16" {
  let raw = b"\xFF\xFF\x00\x00\x80\x00"
  let decoded = expect_ok(
    @channel.encode_raw(raw),
    3,
    1,
    @spec.Depth::Bit16,
    false,
  )
  inspect(decoded.sample_at(0, 0) == Some(1.0), content="true")
  inspect(decoded.sample_at(0, 1) == Some(0.0), content="true")
  inspect(decoded.sample_at(0, 2) == Some(32768.0 / 65535.0), content="true")
}

///|
/// 32 位样本按 IEEE 单精度解释，超出 [0, 1] 也原样返回。
test "sample_at_bit32" {
  let raw = concat([u32(0x3F800000), u32(0x3F000000), u32(0x40000000)])
  let decoded = expect_ok(
    @channel.encode_raw(raw),
    3,
    1,
    @spec.Depth::Bit32,
    false,
  )
  inspect(decoded.sample_at(0, 0) == Some(1.0), content="true")
  inspect(decoded.sample_at(0, 1) == Some(0.5), content="true")
  inspect(decoded.sample_at(0, 2) == Some(2.0), content="true")
}

///|
/// 1 位位图按高位在前取位，行宽向上取整到字节。
test "sample_at_bit1" {
  let raw = b"\x80\x40"
  inspect(@channel.row_bytes(10, @spec.Depth::Bit1), content="2")
  let decoded = expect_ok(
    @channel.encode_raw(raw),
    10,
    1,
    @spec.Depth::Bit1,
    false,
  )
  inspect(decoded.sample_at(0, 0) == Some(1.0), content="true")
  inspect(decoded.sample_at(0, 1) == Some(0.0), content="true")
  inspect(decoded.sample_at(0, 8) == Some(0.0), content="true")
  inspect(decoded.sample_at(0, 9) == Some(1.0), content="true")
}

///|
/// 越界取样返回 `None`。
test "sample_at_out_of_bounds" {
  let decoded = expect_ok(
    @channel.encode_raw(b"\x00\x01"),
    1,
    1,
    @spec.Depth::Bit8,
    false,
  )
  inspect(decoded.sample_at(-1, 0) == None, content="true")
  inspect(decoded.sample_at(0, 1) == None, content="true")
  inspect(decoded.sample_at(1, 0) == None, content="true")
}

///|
/// 位深的字节宽度与行宽。
test "row_bytes_by_depth" {
  inspect(@channel.bytes_per_sample(@spec.Depth::Bit1), content="1")
  inspect(@channel.bytes_per_sample(@spec.Depth::Bit8), content="1")
  inspect(@channel.bytes_per_sample(@spec.Depth::Bit16), content="2")
  inspect(@channel.bytes_per_sample(@spec.Depth::Bit32), content="4")
  inspect(@channel.row_bytes(101, @spec.Depth::Bit8), content="101")
  inspect(@channel.row_bytes(101, @spec.Depth::Bit16), content="202")
  inspect(@channel.row_bytes(101, @spec.Depth::Bit32), content="404")
  inspect(@channel.row_bytes(101, @spec.Depth::Bit1), content="13")
  inspect(@channel.row_bytes(0, @spec.Depth::Bit8), content="0")
}

///|
/// 统一的 `encode` 入口在 Raw 下与 `encode_raw` 等价。
test "encode_dispatch_raw" {
  let raw = b"\x01\x02"
  let encoded = match
    @channel.encode(raw, 2, 1, @spec.Depth::Bit8, false, @spec.Compression::Raw) {
    Err(e) => abort("encode failed: \{e}")
    Ok(v) => v
  }
  inspect(encoded == @channel.encode_raw(raw), content="true")
}

///|
/// ZIP 往返：压缩方式 2，解压后与原始样本一致。
test "zip_roundtrip" {
  let raw = b"\x00\x10\x20\x30\x40\x50"
  let encoded = @channel.encode_zip(raw, 3, 2, @spec.Depth::Bit8, false)
  inspect(encoded[0] == b'\x00' && encoded[1] == b'\x02', content="true")
  let decoded = expect_ok(encoded, 3, 2, @spec.Depth::Bit8, false)
  inspect(decoded.compression(), content="Zip")
  inspect(decoded.bytes() == raw, content="true")
}

///|
/// 带预测的 ZIP 往返（8 位）。
test "zip_prediction_roundtrip_bit8" {
  let raw = b"\x0A\x0C\x0F\xFF\xFE\xFD"
  let encoded = @channel.encode_zip(raw, 3, 2, @spec.Depth::Bit8, true)
  inspect(encoded[0] == b'\x00' && encoded[1] == b'\x03', content="true")
  let decoded = expect_ok(encoded, 3, 2, @spec.Depth::Bit8, false)
  inspect(decoded.compression(), content="ZipPrediction")
  inspect(decoded.bytes() == raw, content="true")
}

///|
/// 预测按行独立：每行第一个样本不做 delta。
test "zip_prediction_forward_delta_bit8" {
  let encoded = @channel.encode_zip(
    b"\x0A\x0C\x0F",
    3,
    1,
    @spec.Depth::Bit8,
    true,
  )
  let payload = @zlib.decompress(encoded[2:]) catch {
    e => abort("zlib decode failed: \{e}")
  }
  inspect(payload == b"\x0A\x02\x03", content="true")
}

///|
/// 16 位预测按样本相加，不能拆成字节相加（否则丢掉进位）。
test "zip_prediction_roundtrip_bit16" {
  let raw = concat([u16(100), u16(250), u16(251), u16(65535), u16(0)])
  let encoded = @channel.encode_zip(raw, 5, 1, @spec.Depth::Bit16, true)
  let payload = @zlib.decompress(encoded[2:]) catch {
    e => abort("zlib decode failed: \{e}")
  }
  let expected = concat([u16(100), u16(150), u16(1), u16(65284), u16(1)])
  inspect(payload == expected, content="true")
  let decoded = expect_ok(encoded, 5, 1, @spec.Depth::Bit16, false)
  inspect(decoded.bytes() == raw, content="true")
}

///|
/// 32 位预测按行拆成 4 个字节平面整行逐字节 delta，而不是按 4 字节整数累加。
test "zip_prediction_roundtrip_bit32" {
  let row = concat([u32(0x3F800000), u32(0x3FC00000), u32(0x00000000)])
  let raw = concat([row, row])
  let encoded = @channel.encode_zip(raw, 3, 2, @spec.Depth::Bit32, true)
  let payload = @zlib.decompress(encoded[2:]) catch {
    e => abort("zlib decode failed: \{e}")
  }
  // 每行 12 字节平面序列：3F 3F 00 | 80 C0 00 | 00 00 00 | 00 00 00，
  // 逐字节 delta 后为 3F 00 C1 80 40 40 00 00 00 00 00 00；行间独立。
  let encoded_row = b"\x3F\x00\xC1\x80\x40\x40\x00\x00\x00\x00\x00\x00"
  inspect(payload == concat([encoded_row, encoded_row]), content="true")
  let decoded = expect_ok(encoded, 3, 2, @spec.Depth::Bit32, false)
  inspect(decoded.bytes() == raw, content="true")
}

///|
/// 解压结果少于声明尺寸：报错，而不是补零。
test "zip_output_size_mismatch" {
  let encoded = @channel.encode_zip(b"\x01\x02", 2, 1, @spec.Depth::Bit8, false)
  let message = expect_error(encoded, 4, 1, @spec.Depth::Bit8, false)
  inspect(
    message,
    content="malformed structure: channel: zlib produced 2 byte(s), expected 4",
  )
}

///|
/// 解压结果超过声明尺寸：由 `max_output_bytes` 拦住，防解压炸弹。
test "zip_output_limit" {
  let encoded = @channel.encode_zip(
    b"\x01\x02\x03\x04",
    4,
    1,
    @spec.Depth::Bit8,
    false,
  )
  let message = expect_error(encoded, 2, 1, @spec.Depth::Bit8, false)
  inspect(
    message.has_prefix(
      "malformed structure: channel: zlib: OutputLimitExceeded",
    ),
    content="true",
  )
}

///|
/// 非法 zlib 流。
test "zip_invalid_stream" {
  let data = concat([u16(2), b"not a zlib stream"])
  let message = expect_error(data, 1, 1, @spec.Depth::Bit8, false)
  inspect(
    message.has_prefix("malformed structure: channel: zlib:"),
    content="true",
  )
}

///|
/// 统一的 `encode` 入口分发到 ZIP。
test "encode_dispatch_zip" {
  let raw = b"\x01\x02\x03\x04"
  let encoded = match
    @channel.encode(raw, 4, 1, @spec.Depth::Bit8, false, @spec.Compression::Zip) {
    Err(e) => abort("encode failed: \{e}")
    Ok(v) => v
  }
  inspect(encoded[1] == b'\x02', content="true")
  let decoded = expect_ok(encoded, 4, 1, @spec.Depth::Bit8, false)
  inspect(decoded.bytes() == raw, content="true")
}
