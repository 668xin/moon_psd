///|
/// PackBits（Apple RLE）解码。
///
/// 块头字节 `n` 的含义：
///
/// - `0..127`：随后 `n + 1` 字节原样输出；
/// - `129..255`：随后 1 字节重复 `257 - n` 次（2..128）；
/// - `128`：空操作，编码器偶尔用它填充。
///
/// `expected` 是该行解压后应得的字节数。PSD 的行长度表给出的是精确长度，
/// 因此这里对「少解出」和「多解出」都报错，不做静默截断。
fn packbits_decode(
  input : BytesView,
  expected : Int32,
) -> Result[Bytes, @error.PsdError] {
  let w = @io.Writer::new()
  let n = input.length()
  let mut i = 0
  while i < n {
    let header = input[i].to_int() & 0xFF
    i = i + 1
    if header == 128 {
      continue
    }
    if header < 128 {
      let count = header + 1
      if i + count > n {
        return Err(
          @error.PsdError::Malformed(
            "PACKBITS: literal run needs \{count} byte(s), only \{n - i} left",
          ),
        )
      }
      if w.length() + count > expected {
        return Err(
          @error.PsdError::Malformed(
            "PACKBITS: literal run overflows row (\{w.length()} + \{count} > \{expected})",
          ),
        )
      }
      for k in 0..<count {
        w.write_u8(input[i + k].to_int() & 0xFF)
      }
      i = i + count
    } else {
      let count = 257 - header
      if i >= n {
        return Err(
          @error.PsdError::Malformed(
            "PACKBITS: repeat run is missing its value byte",
          ),
        )
      }
      if w.length() + count > expected {
        return Err(
          @error.PsdError::Malformed(
            "PACKBITS: repeat run overflows row (\{w.length()} + \{count} > \{expected})",
          ),
        )
      }
      let value = input[i].to_int() & 0xFF
      i = i + 1
      for _ in 0..<count {
        w.write_u8(value)
      }
    }
  }
  if w.length() != expected {
    return Err(
      @error.PsdError::Malformed(
        "PACKBITS: decoded \{w.length()} byte(s), expected \{expected}",
      ),
    )
  }
  Ok(w.to_bytes())
}

///|
/// PackBits 编码。
///
/// 连续 3 个及以上相同字节编码为重复块（最长 128），其余走字面量块
/// （最长 128）。最坏情况是一整行都不重复：每 128 字节膨胀 1 字节块头，
/// 压缩后约为原始的 100.8%，不会出现指数级膨胀。
fn packbits_encode(row : BytesView) -> Bytes {
  let w = @io.Writer::new()
  let n = row.length()
  let mut i = 0
  while i < n {
    let mut run = 1
    while i + run < n && run < 128 && row[i + run] == row[i] {
      run = run + 1
    }
    if run >= 3 {
      w.write_u8(257 - run)
      w.write_u8(row[i].to_int() & 0xFF)
      i = i + run
    } else {
      let start = i
      let mut len = 0
      while i < n && len < 128 {
        // 遇到下一个「三连相同」就停下，把它留给重复块。
        if i + 2 < n && row[i] == row[i + 1] && row[i] == row[i + 2] {
          break
        }
        i = i + 1
        len = len + 1
      }
      w.write_u8(len - 1)
      for k in 0..<len {
        w.write_u8(row[start + k].to_int() & 0xFF)
      }
    }
  }
  w.to_bytes()
}
