///|
/// `io` 包单元测试：大端整数读取、有符号转换、对齐、边界检查。

///|
test "read_u8_basic" {
  let r = @io.Reader::new(b"\x00\x7F\xFF")
  inspect(r.read_u8_int() == Some(0), content="true")
  inspect(r.read_u8_int() == Some(127), content="true")
  inspect(r.read_u8_int() == Some(255), content="true")
  inspect(r.read_u8_int() == None, content="true")
}

///|
test "read_u16_be_big_endian" {
  // 0x0102 = 258，证明是按大端而非小端解释。
  let r = @io.Reader::new(b"\x01\x02")
  inspect(r.read_u16_be() == Some(258), content="true")
}

///|
test "read_u16_be_eof" {
  let r = @io.Reader::new(b"\x01")
  inspect(r.read_u16_be() == None, content="true")
}

///|
/// 图层计数为 0xFFFF 时必须读成 -1，而不是 65535。
/// 这正是 PSD「负图层数表示首通道含透明」的编码方式。
test "read_i16_be_negative" {
  let r = @io.Reader::new(b"\xFF\xFF")
  inspect(r.read_i16_be() == Some(-1), content="true")
}

///|
test "read_i16_be_positive" {
  let r = @io.Reader::new(b"\x00\x05")
  inspect(r.read_i16_be() == Some(5), content="true")
}

///|
test "read_i16_be_boundary" {
  let r1 = @io.Reader::new(b"\x7F\xFF")
  inspect(r1.read_i16_be() == Some(32767), content="true")
  let r2 = @io.Reader::new(b"\x80\x00")
  inspect(r2.read_i16_be() == Some(-32768), content="true")
}

///|
test "read_u32_be" {
  let r = @io.Reader::new(b"\x00\x01\x00\x02")
  inspect(r.read_u32_be() == Some(65538), content="true")
}

///|
/// 0xFFFFFFFF 作为无符号 32 位是 4294967295，要保真到 Int64。
test "read_u32_be_max" {
  let r = @io.Reader::new(b"\xFF\xFF\xFF\xFF")
  inspect(r.read_u32_be() == Some(4294967295), content="true")
}

///|
/// 超出 Int32 正数范围的 32 位值，按 i32 便捷版应判定失败。
test "read_u32_be_i32_overflow" {
  let r = @io.Reader::new(b"\xFF\xFF\xFF\xFF")
  inspect(r.read_u32_be_i32() == None, content="true")
  let r2 = @io.Reader::new(b"\x7F\xFF\xFF\xFF")
  inspect(r2.read_u32_be_i32() == Some(2147483647), content="true")
}

///|
/// PSB 的 8 字节长度字段：按 4 字节读会得到 0，必须按 8 字节读。
test "read_u64_be" {
  let r = @io.Reader::new(b"\x00\x00\x00\x00\x00\x00\x0F\x30")
  inspect(r.read_u64_be() == Some(3888), content="true")
}

///|
test "read_u64_be_high_word" {
  let r = @io.Reader::new(b"\x00\x00\x00\x01\x00\x00\x00\x00")
  inspect(r.read_u64_be() == Some(4294967296), content="true")
}

///|
test "read_u64_be_eof" {
  let r = @io.Reader::new(b"\x00\x00\x00\x00")
  inspect(r.read_u64_be() == None, content="true")
}

///|
/// 注：断言写成 `== Some(...)` 而不是直接 inspect 返回值，
/// 因为 `Show for Bytes` 在 1.0 RC 已标废弃（建议改用 Debug），
/// 直接显示会引入 deprecation 警告，破坏零警告门禁。
test "read_bytes_and_position" {
  let r = @io.Reader::new(b"8BPS")
  inspect(r.position(), content="0")
  inspect(r.read_bytes(2) == Some(b"8B"), content="true")
  inspect(r.position(), content="2")
  inspect(r.remaining(), content="2")
  inspect(r.read_bytes(2) == Some(b"PS"), content="true")
  inspect(r.is_eof(), content="true")
}

///|
test "read_bytes_out_of_range" {
  let r = @io.Reader::new(b"8BPS")
  inspect(r.read_bytes(5) == None, content="true")
  // 越界失败不应推进游标。
  inspect(r.position(), content="0")
}

///|
test "skip_and_bounds" {
  let r = @io.Reader::new(b"abcdef")
  inspect(r.skip(3), content="true")
  inspect(r.position(), content="3")
  inspect(r.skip(10), content="false")
  inspect(r.position(), content="3")
}

///|
/// Pascal 字符串按 4 字节对齐：长度前缀 2 字节 + 内容，补齐到 4 的倍数。
test "align_to_4" {
  let r = @io.Reader::new(b"\x00\x00\x00\x00\x00\x00\x00\x00")
  inspect(r.skip(2), content="true")
  inspect(r.align_to(4), content="true")
  inspect(r.position(), content="4")
}

///|
test "align_to_when_already_aligned" {
  let r = @io.Reader::new(b"12345678")
  inspect(r.skip(4), content="true")
  inspect(r.align_to(4), content="true")
  inspect(r.position(), content="4")
}

///|
test "align_to_invalid_argument" {
  let r = @io.Reader::new(b"1234")
  inspect(r.align_to(0), content="false")
  inspect(r.align_to(-4), content="false")
  inspect(r.position(), content="0")
}

///|
test "seek_valid_and_invalid" {
  let r = @io.Reader::new(b"abcdef")
  inspect(r.seek(4), content="true")
  inspect(r.position(), content="4")
  inspect(r.seek(99), content="false")
  inspect(r.seek(-1), content="false")
  inspect(r.position(), content="4")
}

///|
test "read_sized_block_2byte" {
  let r = @io.Reader::new(b"\x00\x03abcXYZ")
  inspect(r.read_sized_block() == Some(b"abc"), content="true")
  inspect(r.position(), content="5")
}

///|
test "read_sized_block32" {
  let r = @io.Reader::new(b"\x00\x00\x00\x02hi")
  inspect(r.read_sized_block32() == Some(b"hi"), content="true")
  inspect(r.position(), content="6")
}

///|
test "rest" {
  let r = @io.Reader::new(b"8BPSxxxx")
  inspect(r.skip(4), content="true")
  // rest() 直接返回 Bytes（不是 Option），因为它是「剩余部分」而非可能失败的读。
  inspect(r.rest().length(), content="4")
}
