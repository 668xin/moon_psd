///|
/// 混合模式的数学实现。
///
/// 只做纯函数计算：输入输出都是归一化到 [0, 1] 的 `Double`，不接触字节与图层结构。
/// 可分离模式逐通道套公式；色相 / 饱和度 / 颜色 / 明度按 W3C Compositing and
/// Blending 的 `SetLum` / `SetSat` / `ClipColor` 实现，其余四种按 psd-tools
/// 1.27.0 的 `composite/blend.py` 对齐。

///|
/// 归一化 RGB 颜色，分量在 [0, 1]。
pub struct Rgb {
  r : Double
  g : Double
  b : Double
}

///|
/// 构造一个颜色。
pub fn Rgb::new(r : Double, g : Double, b : Double) -> Rgb {
  { r, g, b, }
}

///|
/// 红色分量。
pub fn Rgb::r(self : Rgb) -> Double {
  self.r
}

///|
/// 绿色分量。
pub fn Rgb::g(self : Rgb) -> Double {
  self.g
}

///|
/// 蓝色分量。
pub fn Rgb::b(self : Rgb) -> Double {
  self.b
}

///|
/// 相对亮度，权重与 Photoshop 一致（0.3 / 0.59 / 0.11）。
pub fn Rgb::luminosity(self : Rgb) -> Double {
  0.3 * self.r + 0.59 * self.g + 0.11 * self.b
}

///|
/// 把三个分量夹到 [0, 1]。
pub fn Rgb::clamp(self : Rgb) -> Rgb {
  { r: clamp01(self.r), g: clamp01(self.g), b: clamp01(self.b), }
}

///|
/// 夹到 [0, 1]。NaN 归 0。
fn clamp01(value : Double) -> Double {
  if value.is_nan() {
    0.0
  } else if value < 0.0 {
    0.0
  } else if value > 1.0 {
    1.0
  } else {
    value
  }
}

///|
/// 颜色加深。`source` 为 0 时结果固定为 0。
fn color_burn(base : Double, source : Double) -> Double {
  if source <= 0.0 {
    0.0
  } else {
    1.0 - min_double(1.0, (1.0 - base) / source)
  }
}

///|
/// 颜色减淡。`source` 为 1 时结果固定为 1。
fn color_dodge(base : Double, source : Double) -> Double {
  if source >= 1.0 {
    1.0
  } else {
    min_double(1.0, base / (1.0 - source))
  }
}

///|
/// 柔光。W3C 公式，`D(x)` 在 x ≤ 0.25 时用多项式，否则用平方根。
fn soft_light(base : Double, source : Double) -> Double {
  if source <= 0.5 {
    base - (1.0 - 2.0 * source) * base * (1.0 - base)
  } else {
    let d = if base <= 0.25 {
      ((16.0 * base - 12.0) * base + 4.0) * base
    } else {
      base.sqrt()
    }
    base + (2.0 * source - 1.0) * (d - base)
  }
}

///|
/// 两个 `Double` 取小。
fn min_double(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// 两个 `Double` 取大。
fn max_double(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// 逐通道混合。
///
/// 只对**可分离**模式有意义；色相 / 饱和度 / 颜色 / 明度在这里退化为返回
/// 混合色，调用方应当改用 `blend_rgb`。
pub fn blend_channel(
  mode : @spec.BlendMode,
  base : Double,
  source : Double,
) -> Double {
  match mode {
    @spec.BlendMode::PassThrough | @spec.BlendMode::Normal => source
    // 溶解的效果来自按不透明度做像素级取舍，颜色本身等同正常。
    @spec.BlendMode::Dissolve => source
    @spec.BlendMode::Darken => min_double(base, source)
    @spec.BlendMode::Multiply => base * source
    @spec.BlendMode::ColorBurn => color_burn(base, source)
    @spec.BlendMode::LinearBurn => max_double(0.0, base + source - 1.0)
    @spec.BlendMode::DarkerColor => min_double(base, source)
    @spec.BlendMode::Lighten => max_double(base, source)
    @spec.BlendMode::Screen => base + source - base * source
    @spec.BlendMode::ColorDodge => color_dodge(base, source)
    @spec.BlendMode::LinearDodge => min_double(1.0, base + source)
    @spec.BlendMode::LighterColor => max_double(base, source)
    // 叠加 = 以底色为「源」的强光。
    @spec.BlendMode::Overlay => hard_light(source, base)
    @spec.BlendMode::SoftLight => soft_light(base, source)
    @spec.BlendMode::HardLight => hard_light(base, source)
    @spec.BlendMode::VividLight =>
      if source <= 0.5 {
        color_burn(base, 2.0 * source)
      } else {
        color_dodge(base, 2.0 * source - 1.0)
      }
    @spec.BlendMode::LinearLight => clamp01(base + 2.0 * source - 1.0)
    @spec.BlendMode::PinLight =>
      if source <= 0.5 {
        min_double(base, 2.0 * source)
      } else {
        max_double(base, 2.0 * source - 1.0)
      }
    @spec.BlendMode::HardMix => if base + source >= 1.0 { 1.0 } else { 0.0 }
    @spec.BlendMode::Difference => (base - source).abs()
    @spec.BlendMode::Exclusion => base + source - 2.0 * base * source
    @spec.BlendMode::Subtract => max_double(0.0, base - source)
    @spec.BlendMode::Divide =>
      if source <= 0.0 {
        1.0
      } else {
        min_double(1.0, base / source)
      }
    // 非可分离模式：由 `blend_rgb` 处理，这里给一个可预期的退化值。
    @spec.BlendMode::Hue
    | @spec.BlendMode::Saturation
    | @spec.BlendMode::Color
    | @spec.BlendMode::Luminosity => source
  }
}

///|
/// 强光。
fn hard_light(base : Double, source : Double) -> Double {
  if source <= 0.5 {
    2.0 * base * source
  } else {
    1.0 - 2.0 * (1.0 - base) * (1.0 - source)
  }
}

///|
/// 饱和度：三通道最大值与最小值之差。
fn saturation_of(color : Rgb) -> Double {
  max_double(max_double(color.r, color.g), color.b) -
  min_double(min_double(color.r, color.g), color.b)
}

///|
/// `SetSat`：把颜色的饱和度改成 `s`，保持各分量的相对大小顺序。
fn set_sat(color : Rgb, s : Double) -> Rgb {
  let values : Array[Double] = [color.r, color.g, color.b]
  let order : Array[Int32] = [0, 1, 2]
  // 三元素插入排序，稳定且不依赖其他包。
  let mut i = 1
  while i < 3 {
    let mut j = i
    while j > 0 && values[order[j - 1]] > values[order[j]] {
      let tmp = order[j - 1]
      order[j - 1] = order[j]
      order[j] = tmp
      j = j - 1
    }
    i = i + 1
  }
  let lo = order[0]
  let mid = order[1]
  let hi = order[2]
  let minimum = values[lo]
  let maximum = values[hi]
  let out : Array[Double] = [0.0, 0.0, 0.0]
  if maximum > minimum {
    out[mid] = (values[mid] - minimum) * s / (maximum - minimum)
    out[hi] = s
  }
  Rgb::new(out[0], out[1], out[2])
}

///|
/// `ClipColor`：把超出 [0, 1] 的分量按亮度等比收回来。
fn clip_color(color : Rgb) -> Rgb {
  let l = color.luminosity()
  let n = min_double(min_double(color.r, color.g), color.b)
  let x = max_double(max_double(color.r, color.g), color.b)
  let mut r = color.r
  let mut g = color.g
  let mut b = color.b
  if n < 0.0 {
    if l - n > 1.0e-12 {
      let scale = l / (l - n)
      r = l + (r - l) * scale
      g = l + (g - l) * scale
      b = l + (b - l) * scale
    } else {
      r = 0.0
      g = 0.0
      b = 0.0
    }
  }
  if x > 1.0 {
    if x - l > 1.0e-12 {
      let scale = (1.0 - l) / (x - l)
      r = l + (r - l) * scale
      g = l + (g - l) * scale
      b = l + (b - l) * scale
    } else {
      r = 1.0
      g = 1.0
      b = 1.0
    }
  }
  Rgb::new(r, g, b)
}

///|
/// `SetLum`：把颜色的亮度改成 `l`。
fn set_lum(color : Rgb, l : Double) -> Rgb {
  let delta = l - color.luminosity()
  clip_color(Rgb::new(color.r + delta, color.g + delta, color.b + delta))
}

///|
/// 整色混合。非可分离模式在这里实现，其余模式逐通道套 `blend_channel`。
pub fn blend_rgb(mode : @spec.BlendMode, base : Rgb, source : Rgb) -> Rgb {
  let result = match mode {
    @spec.BlendMode::DarkerColor =>
      if source.luminosity() < base.luminosity() {
        source
      } else {
        base
      }
    @spec.BlendMode::LighterColor =>
      if source.luminosity() > base.luminosity() {
        source
      } else {
        base
      }
    @spec.BlendMode::Hue =>
      set_lum(set_sat(source, saturation_of(base)), base.luminosity())
    @spec.BlendMode::Saturation =>
      set_lum(set_sat(base, saturation_of(source)), base.luminosity())
    @spec.BlendMode::Color => set_lum(source, base.luminosity())
    @spec.BlendMode::Luminosity => set_lum(base, source.luminosity())
    _ =>
      Rgb::new(
        blend_channel(mode, base.r, source.r),
        blend_channel(mode, base.g, source.g),
        blend_channel(mode, base.b, source.b),
      )
  }
  result.clamp()
}
