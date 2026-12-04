///|
/// 色彩空间转换测试：灰度与 CMYK 手算钉值，Lab 用标准参考值并做往返校验。

///|
fn close(actual : Double, expected : Double) -> Unit {
  let diff = actual - expected
  let magnitude = if diff < 0.0 { -diff } else { diff }
  if magnitude > 1.0e-3 {
    abort("expected \{expected}, got \{actual}")
  }
}

///|
test "colorspace/gray" {
  close(@colorspace.rgb_to_gray(1.0, 1.0, 1.0), 1.0)
  close(@colorspace.rgb_to_gray(0.5, 0.5, 0.5), 0.5)
  close(@colorspace.rgb_to_gray(1.0, 0.0, 0.0), 0.3)
  let (r, g, b) = @colorspace.gray_to_rgb(0.4)
  close(r, 0.4)
  close(g, 0.4)
  close(b, 0.4)
}

///|
test "colorspace/cmyk" {
  let (c, m, y, k) = @colorspace.rgb_to_cmyk(1.0, 0.0, 0.0)
  close(c, 0.0)
  close(m, 1.0)
  close(y, 1.0)
  close(k, 0.0)
  let (c, m, y, k) = @colorspace.rgb_to_cmyk(0.0, 0.0, 0.0)
  close(c, 0.0)
  close(m, 0.0)
  close(y, 0.0)
  close(k, 1.0)
  let colors = [(0.2, 0.4, 0.6), (0.9, 0.1, 0.3), (0.5, 0.5, 0.5)]
  for color in colors {
    let (c, m, y, k) = @colorspace.rgb_to_cmyk(color.0, color.1, color.2)
    let (r, g, b) = @colorspace.cmyk_to_rgb(c, m, y, k)
    close(r, color.0)
    close(g, color.1)
    close(b, color.2)
  }
}

///|
test "colorspace/lab" {
  let (l, a, b) = @colorspace.rgb_to_lab(1.0, 1.0, 1.0)
  close(l, 100.0)
  close(a, 0.0)
  close(b, 0.0)
  let (l, a, b) = @colorspace.rgb_to_lab(0.0, 0.0, 0.0)
  close(l, 0.0)
  close(a, 0.0)
  close(b, 0.0)
  let (l, a, b) = @colorspace.rgb_to_lab(1.0, 0.0, 0.0)
  close(l, 53.2408)
  close(a, 80.0925)
  close(b, 67.2032)
  let (r, g, b) = @colorspace.lab_to_rgb(l, a, b)
  close(r, 1.0)
  close(g, 0.0)
  close(b, 0.0)
  let colors = [(0.1, 0.2, 0.3), (0.75, 0.5, 0.25), (0.6, 0.9, 0.4)]
  for color in colors {
    let (l, a, b) = @colorspace.rgb_to_lab(color.0, color.1, color.2)
    let (r, g, b) = @colorspace.lab_to_rgb(l, a, b)
    close(r, color.0)
    close(g, color.1)
    close(b, color.2)
  }
}

///|
/// CMYK / Lab / 灰度两两互转（经 RGB 中转）的往返一致性。
test "colorspace/chain" {
  let (c, m, y, k) = @colorspace.gray_to_cmyk(0.5)
  close(@colorspace.cmyk_to_gray(c, m, y, k), 0.5)
  let (l, a, b) = @colorspace.gray_to_lab(0.5)
  close(@colorspace.lab_to_gray(l, a, b), 0.5)
  let (l, a, b) = @colorspace.cmyk_to_lab(0.2, 0.4, 0.6, 0.1)
  let (c, m, y, k) = @colorspace.lab_to_cmyk(l, a, b)
  close(
    @colorspace.cmyk_to_gray(c, m, y, k),
    @colorspace.cmyk_to_gray(0.2, 0.4, 0.6, 0.1),
  )
}
