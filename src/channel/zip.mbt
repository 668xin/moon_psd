///|
/// ZIP 通道（compression = 2 / 3）。
///
/// PSD 的 ZIP 通道数据是一条**完整的 zlib 流**（不是裸 deflate），因此可以整块
/// 交给核心库 `@compress/zlib`。读取时把期望输出长度作为 `max_output_bytes`
/// 上限，解压炸弹会在超过上限时直接失败，而不是先分配一大块内存。
///
/// 带预测的 ZIP 只比普通 ZIP 多一步：解压后按行做 delta 还原。

///|
/// 解压 ZIP 通道，并按需反预测。
fn decode_zip(
  body : Bytes,
  expected : Int32,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  prediction : Bool,
) -> Result[Bytes, @error.PsdError] {
  let out = @zlib.decompress(body, max_output_bytes=expected) catch {
    error => return Err(@error.PsdError::Malformed("channel: zlib: \{error}"))
  }
  if out.length() != expected {
    return Err(
      @error.PsdError::Malformed(
        "channel: zlib produced \{out.length()} byte(s), expected \{expected}",
      ),
    )
  }
  if prediction {
    Ok(undo_prediction(out, width, height, depth))
  } else {
    Ok(out)
  }
}

///|
/// 编码 ZIP 通道。`prediction` 为真时写压缩方式 3，并先做按行 delta。
pub fn encode_zip(
  raw : Bytes,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  prediction : Bool,
) -> Bytes {
  let payload = if prediction {
    apply_prediction(raw, width, height, depth)
  } else {
    raw
  }
  let w = @io.Writer::new()
  w.write_u16_be(if prediction { 3 } else { 2 })
  w.write_bytes(@zlib.compress(payload))
  w.to_bytes()
}
