///|
/// 蒙版取样测试。
///
/// 蒙版的尺寸与坐标全部来自蒙版矩形，测试里刻意把蒙版矩形放在
/// 非原点位置，确保取样时做的是「文档坐标 → 蒙版坐标」的换算，
/// 而不是直接用图层局部坐标。

///|
/// 浮点近似比较。
fn assert_close(actual : Double, expected : Double) -> Unit {
  let diff = actual - expected
  let magnitude = if diff < 0.0 { -diff } else { diff }
  if magnitude > 1.0e-9 {
    abort("expected \{expected}, got \{actual}")
  }
}

///|
/// 用 8 位灰度样本造一个通道数据。
fn gray_channel(
  samples : Bytes,
  width : Int32,
  height : Int32,
) -> @channel.ChannelData {
  let raw = @channel.encode_raw(samples)
  match
    @channel.ChannelData::decode(raw, width, height, @spec.Depth::Bit8, false) {
    Err(e) => abort("failed to build a channel: \{e}")
    Ok(channel) => channel
  }
}

///|
/// 构造一个 2×2、位于 (10, 20) 的蒙版，样本为 0 / 128 / 255 / 64。
fn sample_mask(inverted : Bool, disabled : Bool) -> @mask.MaskPixels {
  let rect = @layer.LayerRect::new(10, 20, 12, 22)
  let data = gray_channel(b"\x00\x80\xff\x40", 2, 2)
  @mask.MaskPixels::new(rect, Some(data), inverted, disabled, 1.0)
}

///|
/// 矩形内按绝对坐标取样。
test "mask/sample_inside_rect" {
  let mask = sample_mask(false, false)
  assert_close(mask.sample(10, 20), 0.0)
  assert_close(mask.sample(10, 21), 128.0 / 255.0)
  assert_close(mask.sample(11, 20), 1.0)
  assert_close(mask.sample(11, 21), 64.0 / 255.0)
}

///|
/// 矩形外取默认颜色。
test "mask/sample_outside_rect" {
  let mask = sample_mask(false, false)
  assert_close(mask.sample(0, 0), 1.0)
  assert_close(mask.sample(9, 20), 1.0)
  assert_close(mask.sample(10, 19), 1.0)
  assert_close(mask.sample(12, 21), 1.0)
}

///|
/// 反相会同时翻转矩形内与矩形外的取值。
test "mask/inverted" {
  let mask = sample_mask(true, false)
  assert_close(mask.sample(10, 20), 1.0)
  assert_close(mask.sample(10, 21), 1.0 - 128.0 / 255.0)
  assert_close(mask.sample(0, 0), 0.0)
}

///|
/// 停用的蒙版恒为 1。
test "mask/disabled" {
  let mask = sample_mask(false, true)
  assert_close(mask.sample(10, 20), 1.0)
  assert_close(mask.sample(0, 0), 1.0)
  assert_close(mask.coverage_mean(), 1.0)
  // 停用只影响合成语义，磁盘上的原始覆盖度仍可查。
  assert_close(
    mask.raw_coverage_mean(),
    (0.0 + 128.0 / 255.0 + 1.0 + 64.0 / 255.0) / 4.0,
  )
  assert_true(mask.is_disabled())
  assert_false(mask.inverted())
  assert_close(mask.default_color(), 1.0)
  assert_eq(mask.rect().top(), 10)
  assert_eq(mask.rect().left(), 20)
  assert_eq(mask.rect().width(), 2)
  let has_data = match mask.data() {
    Some(_) => true
    None => false
  }
  assert_true(has_data)
}

///|
/// 图层局部坐标换算成文档坐标。
test "mask/sample_local" {
  let mask = sample_mask(false, false)
  let layer = @layer.LayerRect::new(10, 20, 14, 24)
  assert_close(mask.sample_local(layer, 0, 0), 0.0)
  assert_close(mask.sample_local(layer, 1, 1), 64.0 / 255.0)
  // 超出蒙版矩形但仍在图层内：取默认颜色。
  assert_close(mask.sample_local(layer, 3, 3), 1.0)
}

///|
/// 空矩形加通道数据时按默认颜色处理，不越界读。
test "mask/empty_rect" {
  let rect = @layer.LayerRect::new(0, 0, 0, 0)
  let data = gray_channel(b"\x0a", 1, 1)
  let mask = @mask.MaskPixels::new(rect, Some(data), false, false, 0.0)
  assert_close(mask.sample(0, 0), 0.0)
  assert_eq(mask.sample_count(), 0L)
  // 通道数据还在，但矩形为空，取样一律走默认颜色。
  assert_true(mask.has_pixels())
}

///|
/// 常量蒙版（只有蒙版头）与覆盖率摘要。
test "mask/constant_and_mean" {
  let rect = @layer.LayerRect::new(0, 0, 2, 2)
  let mask = @mask.MaskPixels::new(rect, None, false, false, 0.25)
  assert_false(mask.has_pixels())
  assert_close(mask.sample(1, 1), 0.25)
  assert_close(mask.coverage_mean(), 0.25)
  assert_eq(mask.sample_count(), 4L)
}
