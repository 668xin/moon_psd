///|
/// 四种色彩空间的互转，输入输出都用 0–1 的归一化分量。
///
/// PSD 里 8 位、16 位、32 位通道最终都归一化到 0–1，
/// 因此这一层不关心存储深度，调用方先做归一化再传进来即可。

///|
/// RGB → 灰度。权重与 `blend` 包的亮度口径一致（0.3 / 0.59 / 0.11）。
pub fn rgb_to_gray(r : Double, g : Double, b : Double) -> Double {
  0.3 * r + 0.59 * g + 0.11 * b
}

///|
/// 灰度 → RGB，三分量相同。
pub fn gray_to_rgb(gray : Double) -> (Double, Double, Double) {
  (gray, gray, gray)
}

///|
/// RGB → CMYK。黑版取 `1 - max(r,g,b)`，是 Photoshop 之外最常见的简易分色；
/// 纯黑时分母为 0，直接返回 (0,0,0,1)。
pub fn rgb_to_cmyk(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double, Double) {
  let k = 1.0 - max3(r, g, b)
  if k >= 1.0 - 1.0e-12 {
    return (0.0, 0.0, 0.0, 1.0)
  }
  let base = 1.0 - k
  ((1.0 - r - k) / base, (1.0 - g - k) / base, (1.0 - b - k) / base, k)
}

///|
/// CMYK → RGB。
pub fn cmyk_to_rgb(
  c : Double,
  m : Double,
  y : Double,
  k : Double,
) -> (Double, Double, Double) {
  ((1.0 - c) * (1.0 - k), (1.0 - m) * (1.0 - k), (1.0 - y) * (1.0 - k))
}

///|
/// RGB → Lab（sRGB、D65 白点，L 范围 0–100）。
pub fn rgb_to_lab(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double) {
  let lr = linearize(r)
  let lg = linearize(g)
  let lb = linearize(b)
  let x = 0.4124564 * lr + 0.3575761 * lg + 0.1804375 * lb
  let y = 0.2126729 * lr + 0.7151522 * lg + 0.0721750 * lb
  let z = 0.0193339 * lr + 0.1191920 * lg + 0.9503041 * lb
  let fx = lab_f(x / 0.95047)
  let fy = lab_f(y / 1.0)
  let fz = lab_f(z / 1.08883)
  (116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))
}

///|
/// Lab → RGB，结果夹取到 0–1。
pub fn lab_to_rgb(
  l : Double,
  a : Double,
  b : Double,
) -> (Double, Double, Double) {
  let fy = (l + 16.0) / 116.0
  let fx = fy + a / 500.0
  let fz = fy - b / 200.0
  let x = 0.95047 * lab_f_inv(fx)
  let y = 1.0 * lab_f_inv(fy)
  let z = 1.08883 * lab_f_inv(fz)
  let lr = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z
  let lg = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z
  let lb = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z
  (to_srgb(lr), to_srgb(lg), to_srgb(lb))
}

///|
/// CMYK → Lab（经 RGB 中转）。
pub fn cmyk_to_lab(
  c : Double,
  m : Double,
  y : Double,
  k : Double,
) -> (Double, Double, Double) {
  let (r, g, b) = cmyk_to_rgb(c, m, y, k)
  rgb_to_lab(r, g, b)
}

///|
/// Lab → CMYK（经 RGB 中转）。
pub fn lab_to_cmyk(
  l : Double,
  a : Double,
  b : Double,
) -> (Double, Double, Double, Double) {
  let (r, g, b) = lab_to_rgb(l, a, b)
  rgb_to_cmyk(r, g, b)
}

///|
/// CMYK → 灰度。
pub fn cmyk_to_gray(c : Double, m : Double, y : Double, k : Double) -> Double {
  let (r, g, b) = cmyk_to_rgb(c, m, y, k)
  rgb_to_gray(r, g, b)
}

///|
/// 灰度 → CMYK。
pub fn gray_to_cmyk(gray : Double) -> (Double, Double, Double, Double) {
  let (r, g, b) = gray_to_rgb(gray)
  rgb_to_cmyk(r, g, b)
}

///|
/// Lab → 灰度。
pub fn lab_to_gray(l : Double, a : Double, b : Double) -> Double {
  let (r, g, b) = lab_to_rgb(l, a, b)
  rgb_to_gray(r, g, b)
}

///|
/// 灰度 → Lab。
pub fn gray_to_lab(gray : Double) -> (Double, Double, Double) {
  let (r, g, b) = gray_to_rgb(gray)
  rgb_to_lab(r, g, b)
}

///|
/// sRGB 传输函数 → 线性光。
fn linearize(v : Double) -> Double {
  let c = clamp01(v)
  if c <= 0.04045 {
    c / 12.92
  } else {
    @math.pow((c + 0.055) / 1.055, 2.4)
  }
}

///|
/// 线性光 → sRGB 传输函数。
fn to_srgb(v : Double) -> Double {
  if v <= 0.0031308 {
    clamp01(12.92 * v)
  } else {
    clamp01(1.055 * @math.pow(v, 1.0 / 2.4) - 0.055)
  }
}

///|
/// Lab 的正向非线性段（t 为相对白点的比值）。
fn lab_f(t : Double) -> Double {
  if t > 216.0 / 24389.0 {
    @math.cbrt(t)
  } else {
    841.0 / 108.0 * t + 4.0 / 29.0
  }
}

///|
/// Lab 的逆向非线性段。
fn lab_f_inv(t : Double) -> Double {
  let cube = t * t * t
  if cube > 216.0 / 24389.0 {
    cube
  } else {
    108.0 / 841.0 * (t - 4.0 / 29.0)
  }
}

///|
fn max3(a : Double, b : Double, c : Double) -> Double {
  a.max(b).max(c)
}

///|
fn clamp01(v : Double) -> Double {
  if v < 0.0 {
    0.0
  } else if v > 1.0 {
    1.0
  } else {
    v
  }
}
