///|
/// 合成管线测试。
///
/// 图层记录字段是私有的，测试直接操作 `LayerPixels` 与 `Canvas`，
/// 覆盖叠加、透明度、混合、剪贴与画布裁剪；`composite()` 的树遍历由这些积木组合。

///|
/// 浮点近似比较。
fn assert_close(actual : Double, expected : Double) -> Unit {
  let diff = actual - expected
  let magnitude = if diff < 0.0 { -diff } else { diff }
  if magnitude > 1.0e-6 {
    abort("expected \{expected}, got \{actual}")
  }
}

///|
/// 造一层纯色像素。
fn solid(
  top : Int32,
  left : Int32,
  width : Int32,
  height : Int32,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> @composite.LayerPixels {
  let rect = @layer.LayerRect::new(top, left, top + height, left + width)
  let pixels = @composite.LayerPixels::new(rect)
  for row in 0..<height {
    for col in 0..<width {
      pixels.set(row, col, r, g, b, a)
    }
  }
  pixels
}

///|
/// 造一段画布尺寸的剪贴蒙版字节。
fn clip_bytes(values : Array[Int32]) -> Bytes {
  let writer = @io.Writer::new()
  for value in values {
    writer.write_u8(value)
  }
  writer.to_bytes()
}

///|
test "composite/single_layer" {
  let canvas = @composite.Canvas::new(2, 2)
  let layer = solid(0, 0, 2, 2, 1.0, 0.0, 0.0, 1.0)
  assert_eq(canvas.draw_layer(layer, @spec.BlendMode::Normal, 1.0), 4)
  let (r, g, b, a) = canvas.rgba_at(1, 1)
  assert_close(r, 1.0)
  assert_close(g, 0.0)
  assert_close(b, 0.0)
  assert_close(a, 1.0)
}

///|
test "composite/opacity_over_transparent" {
  let canvas = @composite.Canvas::new(1, 1)
  let layer = solid(0, 0, 1, 1, 1.0, 1.0, 1.0, 1.0)
  let _ = canvas.draw_layer(layer, @spec.BlendMode::Normal, 0.5)
  let (r, g, b, a) = canvas.rgba_at(0, 0)
  assert_close(r, 1.0)
  assert_close(g, 1.0)
  assert_close(b, 1.0)
  assert_close(a, 0.5)
}

///|
test "composite/over_opaque_backdrop" {
  let canvas = @composite.Canvas::new(1, 1)
  let _ = canvas.draw_layer(
    solid(0, 0, 1, 1, 0.0, 0.0, 1.0, 1.0),
    @spec.BlendMode::Normal,
    1.0,
  )
  let _ = canvas.draw_layer(
    solid(0, 0, 1, 1, 1.0, 0.0, 0.0, 0.5),
    @spec.BlendMode::Normal,
    1.0,
  )
  let (r, g, b, a) = canvas.rgba_at(0, 0)
  assert_close(r, 0.5)
  assert_close(g, 0.0)
  assert_close(b, 0.5)
  assert_close(a, 1.0)
}

///|
test "composite/multiply_mode" {
  let canvas = @composite.Canvas::new(1, 1)
  let _ = canvas.draw_layer(
    solid(0, 0, 1, 1, 1.0, 1.0, 1.0, 1.0),
    @spec.BlendMode::Normal,
    1.0,
  )
  let _ = canvas.draw_layer(
    solid(0, 0, 1, 1, 0.5, 0.5, 0.5, 1.0),
    @spec.BlendMode::Multiply,
    1.0,
  )
  let (r, g, b, a) = canvas.rgba_at(0, 0)
  assert_close(r, 0.5)
  assert_close(g, 0.5)
  assert_close(b, 0.5)
  assert_close(a, 1.0)
}

///|
test "composite/crop_outside_canvas" {
  let canvas = @composite.Canvas::new(2, 2)
  let off = solid(1, 1, 2, 2, 1.0, 0.0, 0.0, 1.0)
  assert_eq(canvas.draw_layer(off, @spec.BlendMode::Normal, 1.0), 1)
  let (_, _, _, inside) = canvas.rgba_at(1, 1)
  let (_, _, _, outside) = canvas.rgba_at(0, 0)
  assert_close(inside, 1.0)
  assert_close(outside, 0.0)
  // 完全在画布外（负坐标）时不写入任何像素。
  let away = solid(-2, -2, 1, 1, 1.0, 0.0, 0.0, 1.0)
  assert_eq(canvas.draw_layer(away, @spec.BlendMode::Normal, 1.0), 0)
}

///|
test "composite/clipping" {
  let canvas = @composite.Canvas::new(2, 2)
  let layer = solid(0, 0, 2, 2, 1.0, 1.0, 0.0, 1.0)
  let clip = clip_bytes([255, 0, 0, 255])
  let _ = canvas.draw_layer_clipped(layer, @spec.BlendMode::Normal, 1.0, clip)
  let (_, _, _, a00) = canvas.rgba_at(0, 0)
  let (_, _, _, a10) = canvas.rgba_at(1, 0)
  let (_, _, _, a01) = canvas.rgba_at(0, 1)
  let (_, _, _, a11) = canvas.rgba_at(1, 1)
  assert_close(a00, 1.0)
  assert_close(a10, 0.0)
  assert_close(a01, 0.0)
  assert_close(a11, 1.0)
}

///|
test "composite/group_blend" {
  let target = @composite.Canvas::new(1, 1)
  let _ = target.draw_layer(
    solid(0, 0, 1, 1, 1.0, 1.0, 1.0, 1.0),
    @spec.BlendMode::Normal,
    1.0,
  )
  let group = @composite.Canvas::new(1, 1)
  let _ = group.draw_layer(
    solid(0, 0, 1, 1, 0.5, 0.5, 0.5, 1.0),
    @spec.BlendMode::Normal,
    1.0,
  )
  let _ = target.blend_from(group, @spec.BlendMode::Multiply, 1.0)
  let (r, _, _, a) = target.rgba_at(0, 0)
  assert_close(r, 0.5)
  assert_close(a, 1.0)
}

///|
test "composite/dissolve_is_deterministic" {
  let first = @composite.Canvas::new(8, 8)
  let second = @composite.Canvas::new(8, 8)
  let layer = solid(0, 0, 8, 8, 1.0, 0.0, 0.0, 1.0)
  let _ = first.draw_layer(layer, @spec.BlendMode::Dissolve, 0.5)
  let _ = second.draw_layer(layer, @spec.BlendMode::Dissolve, 0.5)
  let mut kept = 0
  for y in 0..<8 {
    for x in 0..<8 {
      let (_, _, _, a) = first.rgba_at(x, y)
      let (_, _, _, b) = second.rgba_at(x, y)
      assert_close(a, b)
      assert_true(a == 0.0 || a == 1.0)
      if a > 0.0 {
        kept = kept + 1
      }
    }
  }
  assert_true(kept > 0 && kept < 64)
}

///|
test "composite/to_rgba8" {
  let canvas = @composite.Canvas::new(1, 1)
  let _ = canvas.draw_layer(
    solid(0, 0, 1, 1, 1.0, 0.0, 0.5, 1.0),
    @spec.BlendMode::Normal,
    1.0,
  )
  let bytes = canvas.to_rgba8()
  assert_eq(bytes.length(), 4)
  assert_eq(bytes[0].to_int(), 255)
  assert_eq(bytes[1].to_int(), 0)
  assert_eq(bytes[2].to_int(), 128)
  assert_eq(bytes[3].to_int(), 255)
}

///|
test "composite/layer_pixels_clamp" {
  let pixels = @composite.LayerPixels::new(@layer.LayerRect::new(0, 0, 1, 1))
  pixels.set(0, 0, 2.0, -1.0, 0.5, 3.0)
  assert_close(pixels.r[0], 1.0)
  assert_close(pixels.g[0], 0.0)
  assert_close(pixels.b[0], 0.5)
  assert_close(pixels.a[0], 1.0)
  // 越界写入不 panic，也不改变已有像素。
  pixels.set(5, 5, 1.0, 1.0, 1.0, 0.0)
  assert_close(pixels.a[0], 1.0)
}

///|
test "composite/canvas_initial_state" {
  let canvas = @composite.Canvas::new(3, 2)
  assert_eq(canvas.width(), 3)
  assert_eq(canvas.height(), 2)
  let (r, g, b, a) = canvas.rgba_at(2, 1)
  assert_close(r, 0.0)
  assert_close(g, 0.0)
  assert_close(b, 0.0)
  assert_close(a, 0.0)
}

///|
test "composite/empty_document" {
  let result = @composite.composite(
    @layer.LayerInfo::empty(),
    2,
    2,
    @spec.Depth::Bit8,
    false,
    @composite.CompositeOptions::default(),
  )
  let rendered = match result {
    Err(e) => abort("empty document should render: \{e}")
    Ok(r) => r
  }
  assert_eq(rendered.drawn_layers(), 0)
  assert_eq(rendered.canvas().width(), 2)
  let (_, _, _, a) = rendered.canvas().rgba_at(0, 0)
  assert_close(a, 0.0)
  // 空画布要说明原因，避免用户误判成库坏了。
  assert_eq(rendered.warnings().length(), 1)
  assert_eq(
    rendered.warnings()[0],
    "合成: 文件没有图层记录，画布保持全透明；需要合并图像请读 Image Data 分区",
  )
  // 非法尺寸直接报错，不做静默纠正。
  let invalid = @composite.composite(
    @layer.LayerInfo::empty(),
    0,
    4,
    @spec.Depth::Bit8,
    false,
    @composite.CompositeOptions::default(),
  )
  assert_true(
    match invalid {
      Err(_) => true
      Ok(_) => false
    },
  )
}
