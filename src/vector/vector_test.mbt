///|
/// 矢量路径测试：一条两节点的闭合子路径，坐标为 8.24 定点。

///|
test "vector/vmsk" {
  let w = @io.Writer::new()
  w.write_u32_be(3L)
  w.write_u32_be(1L)
  w.write_u16_be(0)
  w.write_u16_be(2)
  w.write_i16_be(1)
  w.write_u16_be(1)
  w.write_u32_be(0L)
  w.write_u32_be(7L)
  w.write_bytes(b"\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00")
  for selector in [1, 2] {
    w.write_u16_be(selector)
    for v in [0, 0, 8_388_608, 4_194_304, 8_388_608, 8_388_608] {
      w.write_u32_be_i32(v)
    }
  }
  w.write_u16_be(6)
  w.write_bytes(
    b"\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00",
  )
  w.write_u16_be(8)
  w.write_u16_be(1)
  w.write_bytes(
    b"\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00",
  )
  let path = match @vector.VectorPath::parse(w.to_bytes()) {
    Ok(v) => v
    Err(_) => abort("parse failed")
  }
  assert_true(path.inverted())
  assert_false(path.unlinked())
  assert_false(path.disabled())
  assert_eq(path.initial_fill(), 1)
  let subpaths = path.subpaths()
  assert_eq(subpaths.length(), 1)
  assert_true(subpaths[0].closed())
  assert_eq(subpaths[0].operation(), 1)
  assert_eq(subpaths[0].index(), 7)
  let knots = subpaths[0].knots()
  assert_eq(knots.length(), 2)
  assert_eq(knots[0].anchor.y, 0.5)
  assert_eq(knots[0].anchor.x, 0.25)
  assert_eq(knots[1].following.x, 0.5)
}

///|
test "vector/vscg" {
  let w = @io.Writer::new()
  w.write_bytes(b"vscg")
  w.write_u32_be(1L)
  w.write_unicode_string("\u{0000}")
  w.write_u32_be(0L)
  w.write_bytes(b"null")
  w.write_u32_be(0L)
  let stroke = match @vector.vector_stroke(w.to_bytes()) {
    Ok(v) => v
    Err(_) => abort("parse failed")
  }
  assert_eq(stroke.class_id(), "null")
}
