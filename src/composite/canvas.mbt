///|
/// 一层解码后的像素。
///
/// 颜色与透明度都是**未预乘**的归一化值：`r/g/b` 在 [0, 1]，
/// `a` 在 [0, 1] 且与颜色独立。PSD 的图层通道本身就是这种直通语义，
/// 预乘只在合成计算内部临时使用，不会写回。
///
/// 32 位浮点通道可能超出 [0, 1]，解码时按画布语义夹到边界；
/// 需要保留 HDR 原始值的场景应直接读 `@channel.ChannelData`。
pub struct LayerPixels {
  rect : @layer.LayerRect
  width : Int32
  height : Int32
  r : Array[Double]
  g : Array[Double]
  b : Array[Double]
  a : Array[Double]
}

///|
/// 构造一层像素，颜色初始为 0、透明度初始为 1（不透明黑）。
pub fn LayerPixels::new(rect : @layer.LayerRect) -> LayerPixels {
  let width = if rect.width() > 0 { rect.width() } else { 0 }
  let height = if rect.height() > 0 { rect.height() } else { 0 }
  let count = width * height
  {
    rect,
    width,
    height,
    r: Array::make(count, 0.0),
    g: Array::make(count, 0.0),
    b: Array::make(count, 0.0),
    a: Array::make(count, 1.0),
  }
}

///|
/// 写入一个像素。颜色与透明度都会被夹到 [0, 1]，越界坐标忽略。
pub fn LayerPixels::set(
  self : LayerPixels,
  row : Int32,
  col : Int32,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit {
  if row < 0 || row >= self.height || col < 0 || col >= self.width {
    return
  }
  let index = row * self.width + col
  self.r[index] = clamp01(r)
  self.g[index] = clamp01(g)
  self.b[index] = clamp01(b)
  self.a[index] = clamp01(a)
}

///|
/// 夹到 [0, 1]，NaN 归 0。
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
/// 四舍五入到 0–255。
fn round_byte(value : Double) -> Int32 {
  let clamped = clamp01(value) * 255.0
  (clamped + 0.5).to_int()
}

///|
/// 解码一个图层的像素。
///
/// `Ok(None)` 表示这层没有可合成的像素（空矩形、没有颜色通道）；
/// 通道损坏时返回 `Err`，由调用方决定是跳过该层还是整体失败。
///
/// 灰度图层只有通道 0，会把红通道复制到绿蓝；缺少 `-1` 通道时透明度恒为 1。
/// 蒙版通过 `@mask.decode_mask` 接入，按图层局部坐标乘到透明度上。
pub fn LayerPixels::decode(
  info : @layer.LayerInfo,
  record : @layer.LayerRecord,
  depth : @spec.Depth,
  is_psb : Bool,
  max_pixels : Int32,
) -> Result[LayerPixels?, @error.PsdError] {
  let rect = record.rect()
  if rect.is_empty() {
    return Ok(None)
  }
  let total = rect.width().to_int64() * rect.height().to_int64()
  if total > max_pixels.to_int64() {
    return Err(
      @error.PsdError::Malformed(
        "layer '\{record.display_name()}': \{rect.width()}×\{rect.height()} exceeds the pixel limit",
      ),
    )
  }
  let pixels = LayerPixels::new(rect)
  let mut has_color = false
  let mut has_green = false
  let mut has_blue = false
  let mut has_alpha = false
  for channel in record.channels() {
    let id = channel.id()
    let slot = if id == @spec.channel_id_red {
      0
    } else if id == @spec.channel_id_green {
      1
    } else if id == @spec.channel_id_blue {
      2
    } else if id == @spec.channel_id_transparency {
      3
    } else {
      -1
    }
    if slot < 0 {
      continue
    }
    let raw = match info.channel_data(channel) {
      None => continue
      Some(b) => b
    }
    let decoded = match
      @channel.ChannelData::decode(
        raw,
        rect.width(),
        rect.height(),
        depth,
        is_psb,
      ) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if slot == 3 {
      has_alpha = true
    } else {
      has_color = true
      if slot == 1 {
        has_green = true
      }
      if slot == 2 {
        has_blue = true
      }
    }
    for row in 0..<pixels.height {
      for col in 0..<pixels.width {
        match decoded.sample_at(row, col) {
          None => ()
          Some(value) => pixels.set_component(slot, row, col, value)
        }
      }
    }
  }
  if !has_color {
    return Ok(None)
  }
  if !has_green {
    pixels.copy_component(0, 1)
  }
  if !has_blue {
    pixels.copy_component(0, 2)
  }
  if !has_alpha {
    pixels.fill_alpha(1.0)
  }
  match @mask.decode_mask(info, record, depth, is_psb) {
    Err(e) => return Err(e)
    Ok(None) => ()
    Ok(Some(mask)) =>
      for row in 0..<pixels.height {
        for col in 0..<pixels.width {
          let index = row * pixels.width + col
          let factor = mask.sample_local(rect, row, col)
          pixels.a[index] = clamp01(pixels.a[index] * factor)
        }
      }
  }
  Ok(Some(pixels))
}

///|
/// 写一个分量（不做夹取，用于解码时保留原始样本）。
fn LayerPixels::set_component(
  self : LayerPixels,
  slot : Int32,
  row : Int32,
  col : Int32,
  value : Double,
) -> Unit {
  let index = row * self.width + col
  let clamped = clamp01(value)
  match slot {
    0 => self.r[index] = clamped
    1 => self.g[index] = clamped
    2 => self.b[index] = clamped
    _ => self.a[index] = clamped
  }
}

///|
/// 把一个分量整片复制到另一个分量。
fn LayerPixels::copy_component(
  self : LayerPixels,
  from : Int32,
  to : Int32,
) -> Unit {
  for index in 0..<(self.width * self.height) {
    let value = match from {
      0 => self.r[index]
      1 => self.g[index]
      2 => self.b[index]
      _ => self.a[index]
    }
    match to {
      0 => self.r[index] = value
      1 => self.g[index] = value
      2 => self.b[index] = value
      _ => self.a[index] = value
    }
  }
}

///|
/// 把透明度整片设成同一个值。
fn LayerPixels::fill_alpha(self : LayerPixels, value : Double) -> Unit {
  for index in 0..<(self.width * self.height) {
    self.a[index] = clamp01(value)
  }
}

///|
/// 图层像素的矩形。
pub fn LayerPixels::rect(self : LayerPixels) -> @layer.LayerRect {
  self.rect
}

///|
/// 宽度。
pub fn LayerPixels::width(self : LayerPixels) -> Int32 {
  self.width
}

///|
/// 高度。
pub fn LayerPixels::height(self : LayerPixels) -> Int32 {
  self.height
}

///|
/// 导出 8 位 RGBA 字节流，供 PNG 编码与差分使用。
pub fn LayerPixels::to_rgba8(self : LayerPixels) -> Bytes {
  let writer = @io.Writer::new()
  for index in 0..<(self.width * self.height) {
    writer.write_u8(round_byte(self.r[index]))
    writer.write_u8(round_byte(self.g[index]))
    writer.write_u8(round_byte(self.b[index]))
    writer.write_u8(round_byte(self.a[index]))
  }
  writer.to_bytes()
}

///|
/// 合成画布：RGBA 四分量按像素连续存放，**未预乘**。
///
/// 初始状态是全透明黑。`to_rgba8` 输出的字节序是 R、G、B、A，
/// 可以直接写进 PPM/PNG 之类的编码器。
pub struct Canvas {
  width : Int32
  height : Int32
  pixels : Array[Double]
}

///|
/// 构造一张全透明画布。
pub fn Canvas::new(width : Int32, height : Int32) -> Canvas {
  let w = if width > 0 { width } else { 0 }
  let h = if height > 0 { height } else { 0 }
  { width: w, height: h, pixels: Array::make(w * h * 4, 0.0), }
}

///|
/// 宽度。
pub fn Canvas::width(self : Canvas) -> Int32 {
  self.width
}

///|
/// 高度。
pub fn Canvas::height(self : Canvas) -> Int32 {
  self.height
}

///|
/// 读一个像素，越界返回 (0, 0, 0, 0)。
pub fn Canvas::rgba_at(
  self : Canvas,
  x : Int32,
  y : Int32,
) -> (Double, Double, Double, Double) {
  if x < 0 || x >= self.width || y < 0 || y >= self.height {
    return (0.0, 0.0, 0.0, 0.0)
  }
  let index = (y * self.width + x) * 4
  (
    self.pixels[index],
    self.pixels[index + 1],
    self.pixels[index + 2],
    self.pixels[index + 3],
  )
}

///|
/// 写一个像素，越界忽略。
pub fn Canvas::set_rgba(
  self : Canvas,
  x : Int32,
  y : Int32,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit {
  if x < 0 || x >= self.width || y < 0 || y >= self.height {
    return
  }
  let index = (y * self.width + x) * 4
  self.pixels[index] = clamp01(r)
  self.pixels[index + 1] = clamp01(g)
  self.pixels[index + 2] = clamp01(b)
  self.pixels[index + 3] = clamp01(a)
}

///|
/// 把一层像素按混合模式与不透明度画到画布上，返回真正被改写的像素数。
pub fn Canvas::draw_layer(
  self : Canvas,
  layer : LayerPixels,
  mode : @spec.BlendMode,
  opacity : Double,
) -> Int32 {
  self.draw_layer_internal(layer, mode, opacity, None)
}

///|
/// 带剪贴蒙版的绘制。`clip` 是与画布同尺寸的 8 位透明度（0–255），
/// 来自基底图层的透明度；剪贴层最终透明度会乘上这个系数。
pub fn Canvas::draw_layer_clipped(
  self : Canvas,
  layer : LayerPixels,
  mode : @spec.BlendMode,
  opacity : Double,
  clip : Bytes,
) -> Int32 {
  self.draw_layer_internal(layer, mode, opacity, Some(clip))
}

///|
/// 绘制实现。画布外的部分直接裁掉，不参与循环。
fn Canvas::draw_layer_internal(
  self : Canvas,
  layer : LayerPixels,
  mode : @spec.BlendMode,
  opacity : Double,
  clip : Bytes?,
) -> Int32 {
  let rect = layer.rect
  let x0 = if rect.left() < 0 { 0 } else { rect.left() }
  let y0 = if rect.top() < 0 { 0 } else { rect.top() }
  let x1 = if rect.right() > self.width { self.width } else { rect.right() }
  let y1 = if rect.bottom() > self.height { self.height } else { rect.bottom() }
  let effective = if mode.is_pass_through() {
    @spec.BlendMode::Normal
  } else {
    mode
  }
  let is_dissolve = match effective {
    @spec.BlendMode::Dissolve => true
    _ => false
  }
  let mut touched = 0
  for y in y0..<y1 {
    for x in x0..<x1 {
      let row = y - rect.top()
      let col = x - rect.left()
      let index = row * layer.width + col
      let mut alpha = layer.a[index] * opacity
      match clip {
        None => ()
        Some(bytes) => {
          let clip_index = y * self.width + x
          if clip_index >= 0 && clip_index < bytes.length() {
            let factor = (bytes[clip_index].to_int() & 0xFF).to_double() / 255.0
            alpha = alpha * factor
          }
        }
      }
      if is_dissolve {
        alpha = if dissolve_threshold(x, y) < alpha { 1.0 } else { 0.0 }
      }
      if alpha <= 0.0 {
        continue
      }
      let (br, bg, bb, ba) = self.rgba_at(x, y)
      let out = mix_pixel(
        effective,
        br,
        bg,
        bb,
        ba,
        layer.r[index],
        layer.g[index],
        layer.b[index],
        alpha,
      )
      self.set_rgba(x, y, out.0, out.1, out.2, out.3)
      touched = touched + 1
    }
  }
  touched
}

///|
/// 把另一张画布按混合模式与不透明度叠上来（用于图层组）。
///
/// 组内的子层已经在 `source` 里合成完毕，这里把整张 `source` 当作一层来处理；
/// `PassThrough` 由调用方决定是否走这条路，走到这里时会退化为 `Normal`。
pub fn Canvas::blend_from(
  self : Canvas,
  source : Canvas,
  mode : @spec.BlendMode,
  opacity : Double,
) -> Int32 {
  let effective = if mode.is_pass_through() {
    @spec.BlendMode::Normal
  } else {
    mode
  }
  let is_dissolve = match effective {
    @spec.BlendMode::Dissolve => true
    _ => false
  }
  let width = if source.width < self.width { source.width } else { self.width }
  let height = if source.height < self.height {
    source.height
  } else {
    self.height
  }
  let mut touched = 0
  for y in 0..<height {
    for x in 0..<width {
      let (sr, sg, sb, sa) = source.rgba_at(x, y)
      let mut alpha = sa * opacity
      if is_dissolve {
        alpha = if dissolve_threshold(x, y) < alpha { 1.0 } else { 0.0 }
      }
      if alpha <= 0.0 {
        continue
      }
      let (br, bg, bb, ba) = self.rgba_at(x, y)
      let out = mix_pixel(effective, br, bg, bb, ba, sr, sg, sb, alpha)
      self.set_rgba(x, y, out.0, out.1, out.2, out.3)
      touched = touched + 1
    }
  }
  touched
}

///|
/// 单像素合成。
///
/// 采用 W3C Compositing and Blending 的 source-over 公式：
///
/// ```text
/// Cs' = (1 - ab) * Cs + ab * B(Cb, Cs)
/// ao  = as + ab * (1 - as)
/// Co  = (as * Cs' + (1 - as) * ab * Cb) / ao
/// ```
///
/// 底色完全透明时混合函数不起作用，结果就是源色——这也是「最底层铺在
/// 透明画布上」时不需要特殊分支的原因。
fn mix_pixel(
  mode : @spec.BlendMode,
  br : Double,
  bg : Double,
  bb : Double,
  ba : Double,
  sr : Double,
  sg : Double,
  sb : Double,
  sa : Double,
) -> (Double, Double, Double, Double) {
  let out_alpha = sa + ba * (1.0 - sa)
  if out_alpha <= 0.0 {
    return (0.0, 0.0, 0.0, 0.0)
  }
  let blended = @blend.blend_rgb(
    mode,
    @blend.Rgb::new(br, bg, bb),
    @blend.Rgb::new(sr, sg, sb),
  )
  let w_source = sa * (1.0 - ba)
  let w_blend = sa * ba
  let w_backdrop = (1.0 - sa) * ba
  (
    (w_source * sr + w_blend * blended.r() + w_backdrop * br) / out_alpha,
    (w_source * sg + w_blend * blended.g() + w_backdrop * bg) / out_alpha,
    (w_source * sb + w_blend * blended.b() + w_backdrop * bb) / out_alpha,
    out_alpha,
  )
}

///|
/// 溶解模式的确定性阈值。
///
/// Photoshop 的溶解是按概率丢像素，真正实现需要随机数；这里用坐标散列
/// 产生固定阈值，保证同一输入永远得到同一输出，便于测试与差分。
fn dissolve_threshold(x : Int32, y : Int32) -> Double {
  let xx = if x < 0 { -x } else { x }
  let yy = if y < 0 { -y } else { y }
  let hash = (xx * 73 + yy * 151 + xx * yy % 257) % 1000
  hash.to_double() / 1000.0
}

///|
/// 导出 8 位 RGBA 字节流，长度为 `width × height × 4`。
pub fn Canvas::to_rgba8(self : Canvas) -> Bytes {
  let writer = @io.Writer::new()
  for y in 0..<self.height {
    for x in 0..<self.width {
      let (r, g, b, a) = self.rgba_at(x, y)
      writer.write_u8(round_byte(r))
      writer.write_u8(round_byte(g))
      writer.write_u8(round_byte(b))
      writer.write_u8(round_byte(a))
    }
  }
  writer.to_bytes()
}

///|
/// 导出每像素 1 字节的透明度，用于剪贴蒙版。
pub fn Canvas::alpha_bytes(self : Canvas) -> Bytes {
  let writer = @io.Writer::new()
  for y in 0..<self.height {
    for x in 0..<self.width {
      let (_, _, _, a) = self.rgba_at(x, y)
      writer.write_u8(round_byte(a))
    }
  }
  writer.to_bytes()
}
