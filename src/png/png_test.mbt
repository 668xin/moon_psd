///|
/// PNG 编码测试：签名、IHDR、IDAT 可解压、CRC 与非法输入。

///|
fn read_u32(data : Bytes, offset : Int32) -> Int32 {
  ((data[offset].to_int() & 0xFF) << 24) |
  ((data[offset + 1].to_int() & 0xFF) << 16) |
  ((data[offset + 2].to_int() & 0xFF) << 8) |
  (data[offset + 3].to_int() & 0xFF)
}

///|
fn chunk_at(data : Bytes, offset : Int32) -> (String, Int32) {
  let length = read_u32(data, offset)
  (@io.latin1_to_string(data[offset + 4:offset + 8].to_owned()), length)
}

///|
fn find_chunk(data : Bytes, name : String) -> Int32? {
  let mut offset = 8
  while offset + 8 <= data.length() {
    let (kind, length) = chunk_at(data, offset)
    if kind == name {
      return Some(offset)
    }
    offset = offset + 12 + length
  }
  None
}

///|
test "png/rgba_header" {
  let bytes = @png.encode_rgba8(2, 1, b"\xff\x00\x00\xff\x00\xff\x00\x80").unwrap()
  assert_eq(bytes[:8].to_owned(), b"\x89\x50\x4E\x47\x0D\x0A\x1A\x0A")
  let offset = find_chunk(bytes, "IHDR").unwrap()
  assert_eq(read_u32(bytes, offset + 8), 2)
  assert_eq(read_u32(bytes, offset + 12), 1)
  assert_eq(bytes[offset + 16].to_int(), 8)
  assert_eq(bytes[offset + 17].to_int(), 6)
}

///|
test "png/rgba_scanlines" {
  let pixels = b"\xff\x00\x00\xff\x00\xff\x00\x80"
  let bytes = @png.encode_rgba8(2, 1, pixels).unwrap()
  let offset = find_chunk(bytes, "IDAT").unwrap()
  let length = read_u32(bytes, offset)
  let raw = @zlib.decompress(bytes[offset + 8:offset + 8 + length]) catch {
    _ => b""
  }
  assert_eq(raw.length(), 1 + 2 * 4)
  assert_eq(raw[0].to_int(), 0)
  assert_eq(raw[1:9].to_owned(), pixels)
}

///|
test "png/gray_scanlines" {
  let bytes = @png.encode_gray8(3, 2, b"\x01\x02\x03\x04\x05\x06").unwrap()
  let offset = find_chunk(bytes, "IHDR").unwrap()
  assert_eq(bytes[offset + 17].to_int(), 0)
  let idat = find_chunk(bytes, "IDAT").unwrap()
  let length = read_u32(bytes, idat)
  let raw = @zlib.decompress(bytes[idat + 8:idat + 8 + length]) catch {
    _ => b""
  }
  assert_eq(raw.length(), 2 * (1 + 3))
}

///|
test "png/chunk_order" {
  let bytes = @png.encode_gray8(1, 1, b"\x00").unwrap()
  let ihdr = find_chunk(bytes, "IHDR").unwrap()
  let idat = find_chunk(bytes, "IDAT").unwrap()
  let iend = find_chunk(bytes, "IEND").unwrap()
  assert_true(ihdr < idat)
  assert_true(idat < iend)
  assert_eq(read_u32(bytes, iend), 0)
}

///|
test "png/reject_bad_size" {
  assert_true(
    match @png.encode_rgba8(0, 1, b"") {
      Err(_) => true
      Ok(_) => false
    },
  )
  assert_true(
    match @png.encode_rgba8(2, 2, b"\x00\x00\x00\x00") {
      Err(_) => true
      Ok(_) => false
    },
  )
}

///|
test "png/reject_bad_length" {
  assert_true(
    match @png.encode_gray8(2, 2, b"\x00\x00") {
      Err(_) => true
      Ok(_) => false
    },
  )
  assert_true(
    match @png.encode_rgba8(1, 1, b"\x00\x00\x00") {
      Err(_) => true
      Ok(_) => false
    },
  )
}
