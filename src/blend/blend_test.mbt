///|
/// 混合模式单元测试。
///
/// 可分离模式用手算值逐项钉住；非可分离模式用亮度 / 饱和度守恒关系验证，
/// 公式写错时最容易表现为「亮度漂移」，比逐点比对更容易发现。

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
/// 键与枚举一一对应。
test "blend/key_round_trip" {
  let keys = [
    "pass", "norm", "diss", "dark", "mul ", "idiv", "lbrn", "dkCl", "lite", "scrn",
    "div ", "lddg", "lgCl", "over", "sLit", "hLit", "vLit", "lLit", "pLit", "hMix",
    "diff", "smud", "fsub", "fdiv", "hue ", "sat ", "colr", "lum ",
  ]
  for key in keys {
    let mode = @spec.BlendMode::from_key(key)
    assert_eq(mode.key(), key)
    assert_eq(@spec.BlendMode::from_key(key), mode)
    assert_true(@spec.BlendMode::is_valid_key(key))
  }
  assert_false(@spec.BlendMode::is_valid_key("xxxx"))
  assert_eq(@spec.BlendMode::from_key("xxxx"), @spec.BlendMode::Normal)
}

///|
/// 可分离模式的逐通道公式。
test "blend/separable_formulas" {
  let cases : Array[(@spec.BlendMode, Double, Double, Double)] = [
    (@spec.BlendMode::Normal, 0.3, 0.7, 0.7),
    (@spec.BlendMode::Dissolve, 0.3, 0.7, 0.7),
    (@spec.BlendMode::PassThrough, 0.3, 0.7, 0.7),
    (@spec.BlendMode::Darken, 0.3, 0.7, 0.3),
    (@spec.BlendMode::Lighten, 0.3, 0.7, 0.7),
    (@spec.BlendMode::Multiply, 0.5, 0.5, 0.25),
    (@spec.BlendMode::Screen, 0.5, 0.5, 0.75),
    (@spec.BlendMode::ColorBurn, 0.5, 0.0, 0.0),
    (@spec.BlendMode::ColorBurn, 0.5, 0.25, 0.0),
    (@spec.BlendMode::ColorBurn, 0.75, 0.5, 0.5),
    (@spec.BlendMode::LinearBurn, 0.5, 0.25, 0.0),
    (@spec.BlendMode::LinearBurn, 0.5, 0.75, 0.25),
    (@spec.BlendMode::LinearBurn, 0.25, 0.75, 0.0),
    (@spec.BlendMode::ColorDodge, 0.5, 1.0, 1.0),
    (@spec.BlendMode::ColorDodge, 0.25, 0.5, 0.5),
    (@spec.BlendMode::LinearDodge, 0.2, 0.3, 0.5),
    (@spec.BlendMode::LinearDodge, 0.6, 0.7, 1.0),
    (@spec.BlendMode::Overlay, 0.25, 0.5, 0.25),
    (@spec.BlendMode::Overlay, 0.75, 0.5, 0.75),
    (@spec.BlendMode::HardLight, 0.5, 0.25, 0.25),
    (@spec.BlendMode::HardLight, 0.5, 0.75, 0.75),
    (@spec.BlendMode::SoftLight, 0.5, 0.5, 0.5),
    (@spec.BlendMode::SoftLight, 0.5, 0.0, 0.25),
    (@spec.BlendMode::VividLight, 0.75, 0.25, 0.5),
    (@spec.BlendMode::VividLight, 0.5, 0.75, 1.0),
    (@spec.BlendMode::LinearLight, 0.5, 0.75, 1.0),
    (@spec.BlendMode::LinearLight, 0.5, 0.25, 0.0),
    (@spec.BlendMode::PinLight, 0.4, 0.25, 0.4),
    (@spec.BlendMode::PinLight, 0.4, 0.75, 0.5),
    (@spec.BlendMode::HardMix, 0.5, 0.5, 1.0),
    (@spec.BlendMode::HardMix, 0.2, 0.3, 0.0),
    (@spec.BlendMode::Difference, 0.75, 0.25, 0.5),
    (@spec.BlendMode::Difference, 0.25, 0.75, 0.5),
    (@spec.BlendMode::Exclusion, 0.5, 0.5, 0.5),
    (@spec.BlendMode::Subtract, 0.75, 0.25, 0.5),
    (@spec.BlendMode::Subtract, 0.25, 0.75, 0.0),
    (@spec.BlendMode::Divide, 0.25, 0.5, 0.5),
    (@spec.BlendMode::Divide, 0.5, 0.25, 1.0),
    (@spec.BlendMode::Divide, 0.5, 0.0, 1.0),
  ]
  for entry in cases {
    let (mode, base, source, expected) = entry
    assert_close(@blend.blend_channel(mode, base, source), expected)
  }
}

///|
/// 深色 / 浅色比较整色亮度；非可分离模式只改指定属性。
test "blend/whole_color_modes" {
  let base = @blend.Rgb::new(0.9, 0.1, 0.1)
  let source = @blend.Rgb::new(0.1, 0.1, 0.9)
  let darker = @blend.blend_rgb(@spec.BlendMode::DarkerColor, base, source)
  assert_close(darker.r(), 0.1)
  assert_close(darker.b(), 0.9)
  let lighter = @blend.blend_rgb(@spec.BlendMode::LighterColor, base, source)
  assert_close(lighter.r(), 0.9)
  assert_close(lighter.b(), 0.1)
  assert_close(
    @blend.blend_rgb(@spec.BlendMode::Hue, base, source).luminosity(),
    base.luminosity(),
  )
  assert_close(
    @blend.blend_rgb(@spec.BlendMode::Saturation, base, source).luminosity(),
    base.luminosity(),
  )
  assert_close(
    @blend.blend_rgb(@spec.BlendMode::Color, base, source).luminosity(),
    base.luminosity(),
  )
  assert_close(
    @blend.blend_rgb(@spec.BlendMode::Luminosity, base, source).luminosity(),
    source.luminosity(),
  )
}

///|
/// 结果夹取：极端输入不会产生越界分量。
test "blend/flags_and_clamp" {
  let weird_base = @blend.Rgb::new(-0.5, 0.25, 1.5)
  let weird_source = @blend.Rgb::new(2.0, -1.0, 0.5)
  for
    mode in [
      @spec.BlendMode::Normal,
      @spec.BlendMode::Multiply,
      @spec.BlendMode::LinearDodge,
      @spec.BlendMode::Difference,
      @spec.BlendMode::Hue,
      @spec.BlendMode::Luminosity,
    ] {
    let result = @blend.blend_rgb(mode, weird_base, weird_source)
    assert_true(result.r() >= 0.0 && result.r() <= 1.0)
    assert_true(result.g() >= 0.0 && result.g() <= 1.0)
    assert_true(result.b() >= 0.0 && result.b() <= 1.0)
  }
}
