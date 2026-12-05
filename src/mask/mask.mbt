///|
/// 图层蒙版的像素化结果。
///
/// 蒙版通道（`-2` 用户蒙版 / `-3` 真实用户蒙版）的尺寸取各自的蒙版矩形：
/// `-2` 用用户矩形，`-3` 用真实矩形；按图层矩形解码会读错行长度。
/// 只有真实标志的 `parameters_applied` 置位时才使用 `-3`，否则用 `-2`。
///
/// 取值语义：样本按位深归一化到 [0, 1]，1 表示完全显示；反相取 `1 - value`；
/// 停用时 `sample` / `coverage_mean` 恒为 1（`raw_coverage_mean` 例外，仍返回
/// 磁盘上的原始覆盖度）；矩形为空或只有蒙版头时一律取默认颜色（0 或 255）。
/// 蒙版矩形按规范是**文档绝对坐标**，`is_relative` 在实测文件里不改变矩形语义。
pub struct MaskPixels {
  rect : @layer.LayerRect
  data : @channel.ChannelData?
  inverted : Bool
  disabled : Bool
  default_color : Double
}

///|
/// 构造一个蒙版。
///
/// `data` 为 `None` 表示没有通道像素（空蒙版），此时整层取默认颜色。
pub fn MaskPixels::new(
  rect : @layer.LayerRect,
  data : @channel.ChannelData?,
  inverted : Bool,
  disabled : Bool,
  default_color : Double,
) -> MaskPixels {
  { rect, data, inverted, disabled, default_color, }
}

///|
/// 蒙版矩形（文档绝对坐标）。
pub fn MaskPixels::rect(self : MaskPixels) -> @layer.LayerRect {
  self.rect
}

///|
/// 解码后的蒙版通道数据。`None` 表示只有蒙版头、没有像素（常量蒙版）。
pub fn MaskPixels::data(self : MaskPixels) -> @channel.ChannelData? {
  self.data
}

///|
/// 蒙版是否反相。反相已经体现在 `sample` 的取值里，这里只做查询。
pub fn MaskPixels::inverted(self : MaskPixels) -> Bool {
  self.inverted
}

///|
/// 蒙版是否停用。
///
/// 停用的蒙版在合成中不生效，因此 `sample` / `coverage_mean` 一律返回 1；
/// 若需要文件里存着的原始覆盖度，改用 `raw_coverage_mean`。
pub fn MaskPixels::is_disabled(self : MaskPixels) -> Bool {
  self.disabled
}

///|
/// 默认颜色（矩形外与常量蒙版的取值，已归一化到 [0, 1]）。
pub fn MaskPixels::default_color(self : MaskPixels) -> Double {
  self.default_color
}

///|
/// 是否有真实的通道像素。
pub fn MaskPixels::has_pixels(self : MaskPixels) -> Bool {
  match self.data {
    Some(_) => true
    None => false
  }
}

///|
/// 矩形外的取值：默认颜色，反相时取补。
fn fallback_value(mask : MaskPixels) -> Double {
  let value = mask.default_color
  let clamped = if value < 0.0 {
    0.0
  } else if value > 1.0 {
    1.0
  } else {
    value
  }
  if mask.inverted {
    1.0 - clamped
  } else {
    clamped
  }
}

///|
/// 蒙版在文件里存着的取值，忽略停用标志。
fn sample_stored(mask : MaskPixels, row : Int32, col : Int32) -> Double {
  if mask.rect.is_empty() {
    return fallback_value(mask)
  }
  if row < mask.rect.top() ||
    row >= mask.rect.bottom() ||
    col < mask.rect.left() ||
    col >= mask.rect.right() {
    return fallback_value(mask)
  }
  match mask.data {
    None => fallback_value(mask)
    Some(data) =>
      match data.sample_at(row - mask.rect.top(), col - mask.rect.left()) {
        None => fallback_value(mask)
        Some(value) => if mask.inverted { 1.0 - value } else { value }
      }
  }
}

///|
/// 按文档绝对坐标取蒙版值。停用的蒙版恒为 1（合成语义）。
pub fn MaskPixels::sample(
  self : MaskPixels,
  row : Int32,
  col : Int32,
) -> Double {
  if self.disabled {
    return 1.0
  }
  sample_stored(self, row, col)
}

///|
/// 按图层局部坐标取蒙版值：先把局部坐标加上图层矩形左上角换算成文档坐标。
pub fn MaskPixels::sample_local(
  self : MaskPixels,
  layer : @layer.LayerRect,
  row : Int32,
  col : Int32,
) -> Double {
  self.sample(layer.top() + row, layer.left() + col)
}

///|
/// 蒙版矩形内的样本数。
pub fn MaskPixels::sample_count(self : MaskPixels) -> Int64 {
  if self.rect.is_empty() {
    return 0L
  }
  self.rect.width().to_int64() * self.rect.height().to_int64()
}

///|
/// 蒙版矩形内的平均取值。用于 CLI 摘要与合成诊断，停用时恒为 1。
pub fn MaskPixels::coverage_mean(self : MaskPixels) -> Double {
  if self.disabled {
    return 1.0
  }
  self.raw_coverage_mean()
}

///|
/// 蒙版矩形内的平均取值，**忽略停用标志**。
///
/// 停用蒙版在文件里仍然存着像素；`coverage_mean` 为了贴合合成语义返回 1，
/// 这个函数如实反映磁盘上的数据，用于导出与诊断。
pub fn MaskPixels::raw_coverage_mean(self : MaskPixels) -> Double {
  let count = self.sample_count()
  if count == 0L {
    return fallback_value(self)
  }
  let mut sum = 0.0
  for row in 0..<self.rect.height() {
    for col in 0..<self.rect.width() {
      sum = sum +
        sample_stored(self, self.rect.top() + row, self.rect.left() + col)
    }
  }
  sum / count.to_double()
}

///|
/// 从图层记录里找出指定 ID 的蒙版通道。
fn find_mask_channel(
  record : @layer.LayerRecord,
  id : Int32,
) -> @layer.LayerChannel? {
  for channel in record.channels() {
    if channel.id() == id {
      return Some(channel)
    }
  }
  None
}

///|
/// 解析并解码一个图层的蒙版。
///
/// 返回值语义：
///
/// - `Ok(None)`：该图层没有蒙版；
/// - `Ok(Some(mask))`：有蒙版；`mask.has_pixels()` 为假表示只有蒙版头，
///   合成时整层按默认颜色处理；
/// - `Err`：通道数据损坏（压缩方式非法、长度不足等）。
pub fn decode_mask(
  info : @layer.LayerInfo,
  record : @layer.LayerRecord,
  depth : @spec.Depth,
  is_psb : Bool,
) -> Result[MaskPixels?, @error.PsdError] {
  let mask = match record.mask() {
    None => return Ok(None)
    Some(m) => m
  }
  let inverted = mask.is_inverted()
  let disabled = mask.is_disabled()
  // 只有真实标志的 parameters_applied 置位时才使用 -3 与真实矩形；
  // 否则一律使用 -2 用户蒙版及其矩形。
  let use_real = mask.uses_real_mask()
  let rect = if use_real {
    match mask.real_rect() {
      Some(real) => real
      None => mask.rect()
    }
  } else {
    mask.rect()
  }
  let default_color = if use_real {
    match mask.real_default_color() {
      Some(value) => value
      None => mask.default_color()
    }
  } else {
    mask.default_color()
  }
  let default_value = if default_color == 0 { 0.0 } else { 1.0 }
  let target_id = if use_real {
    @spec.channel_id_real_mask
  } else {
    @spec.channel_id_user_mask
  }
  let channel = match find_mask_channel(record, target_id) {
    None =>
      return Ok(
        Some(MaskPixels::new(rect, None, inverted, disabled, default_value)),
      )
    Some(c) => c
  }
  if rect.is_empty() {
    return Ok(
      Some(MaskPixels::new(rect, None, inverted, disabled, default_value)),
    )
  }
  let raw = match info.channel_data(channel) {
    None =>
      return Ok(
        Some(MaskPixels::new(rect, None, inverted, disabled, default_value)),
      )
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
  Ok(
    Some(
      MaskPixels::new(rect, Some(decoded), inverted, disabled, default_value),
    ),
  )
}
