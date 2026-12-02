///|
/// layer 包内部共用的小工具。只放不依赖具体结构的低层操作。

///|
/// 构造一条「数据不足」错误，把游标位置换算成文件内绝对偏移。
fn eof_at(cur : @io.Reader, base : Int64, need : Int32) -> @error.PsdError {
  @error.PsdError::UnexpectedEof(
    (base + cur.position().to_int64()).to_int(),
    need,
    cur.remaining(),
  )
}

///|
/// 读一个 4 或 8 字节的长度字段。
fn read_length_value(cur : @io.Reader, width : Int32) -> Int64? {
  if width == 8 {
    cur.read_u64_be()
  } else {
    cur.read_u32_be()
  }
}

///|
/// 在给定边界内读一个「4 字节长度 + 内容」的子块。
///
/// 用 `end` 而不是整段数据的剩余量做上界，是为了让一个越界的子块
/// 立刻在它自己的结构里报错，而不是吞掉后面兄弟字段的字节。
fn read_bounded_block(
  cur : @io.Reader,
  end : Int64,
  name : String,
  base_offset : Int64,
) -> Result[Bytes, @error.PsdError] {
  let available = end - cur.position().to_int64()
  if available < 4 {
    return Err(
      @error.PsdError::Malformed(
        "\{name}: need 4 byte(s) for length, got \{available}",
      ),
    )
  }
  let len = match cur.read_u32_be() {
    None => return Err(eof_at(cur, base_offset, 4))
    Some(v) => v
  }
  let left = end - cur.position().to_int64()
  if len < 0 || len > left || len > 0x7FFFFFFFL {
    return Err(@error.PsdError::TruncatedSection(name, len, left))
  }
  match cur.read_bytes(len.to_int()) {
    None => Err(eof_at(cur, base_offset, len.to_int()))
    Some(b) => Ok(b)
  }
}

///|
/// 剩余字节是否全为零。用于把块末端的对齐填充与真正的残余数据区分开。
fn rest_is_zero(cur : @io.Reader) -> Bool {
  let rest = cur.rest()
  for i in 0..<rest.length() {
    if rest[i].to_int() != 0 {
      return false
    }
  }
  true
}
