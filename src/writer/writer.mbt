///|
/// 写盘器：把解析结果或新建模型重新序列化成 PSD / PSB。
///
/// 两条使用路径：
/// 1. **往返**：`Document::new` 接收解析出的四个分区内容，原样写回；
///    图层与资源按结构重新拼装，未知附加块原样带回。
/// 2. **从零生成**：`LayerStack` + `LayerSpec` 建图层，`split_rgba8` /
///    `raw_image_data` 生成合并图像数据，再交给 `Document`。
///
/// 所有长度字段（分区、图层、通道、附加块）都由内容长度现算，
/// 不依赖解析时读到的旧值，避免「原文件长度字段错了，写出来也错」。

///|
/// 一个待写入的图层。
pub struct LayerSpec {
  name : String
  rect : @layer.LayerRect
  mut blend_key : String
  mut opacity : Int32
  mut clipping : Int32
  mut flags : Int32
  /// 通道 ID 与**已编码**数据（含 2 字节压缩方式）。
  channels : Array[(Int32, Bytes)]
  /// 附加信息块（`lsct`、`luni`、`TySh` 等），数据原样。
  tags : Array[(String, Bytes)]
  mask_data : Bytes
  blending_ranges : Bytes
}

///|
/// 图层集合，最终序列化成 Layer and Mask 分区内容。
pub struct LayerStack {
  layers : Array[LayerSpec]
  tags : Array[(String, Bytes)]
  global_mask : Bytes
  /// 尚未闭合的图层组：名字与展开状态，按嵌套顺序保存。
  group_stack : Array[(String, Bool)]
}

///|
/// 一个完整文档。
pub struct Document {
  header : @header.FileHeader
  color_mode_data : Bytes
  resources : Array[@resource.ImageResource]
  /// Layer and Mask 分区内容（不含外层长度字段）。
  layer_and_mask : Bytes?
  image_data : Bytes
}

///|
/// 新建图层。默认正常混合、不透明度 255、可见、无剪贴。
pub fn LayerSpec::new(
  name : String,
  top : Int32,
  left : Int32,
  bottom : Int32,
  right : Int32,
) -> LayerSpec {
  {
    name,
    rect: @layer.LayerRect::new(top, left, bottom, right),
    blend_key: "norm",
    opacity: 255,
    clipping: 0,
    flags: 0,
    channels: [],
    tags: [],
    mask_data: b"",
    blending_ranges: b"",
  }
}

///|
/// 设置混合模式键（不足 4 字符补空格）。
pub fn LayerSpec::set_blend(self : LayerSpec, key : String) -> Unit {
  self.blend_key = key
}

///|
/// 设置不透明度 0–255。
pub fn LayerSpec::set_opacity(self : LayerSpec, value : Int32) -> Unit {
  self.opacity = value
}

///|
/// 设置可见性。标志位 bit 1 置位表示隐藏。
pub fn LayerSpec::set_visible(self : LayerSpec, visible : Bool) -> Unit {
  if visible {
    self.flags = self.flags & 0xFD
  } else {
    self.flags = self.flags | 0x02
  }
}

///|
/// 设置剪贴蒙版标记（0 = 不剪贴，1 = 剪贴到下方图层）。
pub fn LayerSpec::set_clipping(self : LayerSpec, clipping : Bool) -> Unit {
  self.clipping = if clipping { 1 } else { 0 }
}

///|
/// 设置一个已编码通道。
pub fn LayerSpec::set_channel(
  self : LayerSpec,
  id : Int32,
  data : Bytes,
) -> Unit {
  for i in 0..<self.channels.length() {
    if self.channels[i].0 == id {
      self.channels[i] = (id, data)
      return
    }
  }
  self.channels.push((id, data))
}

///|
/// 用 RGBA8 像素填充图层：拆成 R/G/B/A 四个 Raw 通道。
///
/// `rgba` 长度必须是 `宽 × 高 × 4`，否则报错而不是写出一份坏文件。
pub fn LayerSpec::set_rgba8(
  self : LayerSpec,
  rgba : Bytes,
) -> Result[Unit, @error.PsdError] {
  let width = self.rect.width()
  let height = self.rect.height()
  let expected = width.to_int64() * height.to_int64() * 4L
  if rgba.length().to_int64() != expected {
    return Err(
      @error.PsdError::InvalidValue(
        "layer rgba length",
        rgba.length().to_int64(),
      ),
    )
  }
  let planes = split_rgba8(rgba, width, height)
  let ids = [
    @spec.channel_id_red, @spec.channel_id_green, @spec.channel_id_blue, @spec.channel_id_transparency,
  ]
  for i in 0..<4 {
    self.set_channel(ids[i], @channel.encode_raw(planes[i]))
  }
  Ok(())
}

///|
/// 追加一个附加信息块。
pub fn LayerSpec::add_tag(self : LayerSpec, key : String, data : Bytes) -> Unit {
  self.tags.push((key, data))
}

///|
/// 设为图层组标记。`kind`：1 闭合、2 展开、3 组结束。
pub fn LayerSpec::set_group(self : LayerSpec, kind : Int32) -> Unit {
  let w = @io.Writer::new()
  w.write_u32_be_i32(kind)
  self.add_tag("lsct", w.to_bytes())
}

///|
/// 新建文字图层：矩形即文本包围盒，内容与样式写进 `TySh` 附加块。
///
/// 文字图层没有像素通道，标志位 bit 4（像素数据与内容无关）置位，
/// 与 Photoshop 写出的一致。
pub fn LayerSpec::new_text(
  name : String,
  text : String,
  font : String,
  size : Double,
  left : Int32,
  top : Int32,
  right : Int32,
  bottom : Int32,
  red : Double,
  green : Double,
  blue : Double,
) -> LayerSpec {
  let layer = LayerSpec::new(name, top, left, bottom, right)
  layer.flags = 0x10
  layer.add_tag(
    "TySh",
    @text.build_type_tool(
      text, font, size, left, top, right, bottom, red, green, blue,
    ),
  )
  layer
}

///|
/// 调整图层的类型。
pub(all) enum AdjustmentKind {
  /// 纯色填充（`SoCo`），分量取值 0–1。
  SolidColor(Double, Double, Double)
  /// 亮度/对比度（`brit`），取值范围 -100–100。
  BrightnessContrast(Int32, Int32)
}

///|
/// 新建调整图层。没有像素通道，只带一个描述符或参数块。
pub fn LayerSpec::new_adjustment(
  name : String,
  left : Int32,
  top : Int32,
  right : Int32,
  bottom : Int32,
  kind : AdjustmentKind,
) -> LayerSpec {
  let layer = LayerSpec::new(name, top, left, bottom, right)
  layer.flags = 0x10
  match kind {
    SolidColor(r, g, b) =>
      layer.add_tag("SoCo", solid_color_descriptor(r, g, b))
    BrightnessContrast(brightness, contrast) => {
      // 亮度 / 对比度：brightness(i16) + contrast(i16) + mean(u16)
      // + lab_only(u8) + 填充 1 字节，共 8 字节。
      let w = @io.Writer::new()
      w.write_u16_be(brightness & 0xFFFF)
      w.write_u16_be(contrast & 0xFFFF)
      w.write_u16_be(0)
      w.write_u8(0)
      w.write_u8(0)
      layer.add_tag("brit", w.to_bytes())
    }
  }
  layer
}

///|
/// 纯色填充调整层的 `SoCo` 数据：描述符里嵌一个 `RGBC` 颜色描述符。
fn solid_color_descriptor(red : Double, green : Double, blue : Double) -> Bytes {
  let color = @descriptor.Descriptor::new("RGBC")
  color.put_number("Rd  ", red)
  color.put_number("Grn ", green)
  color.put_number("Blu ", blue)
  let root = @descriptor.Descriptor::new("SoCo")
  root.put_descriptor("Clr ", color)
  @descriptor.DescriptorBlock::to_bytes(16, root)
}

///|
/// 新建空图层栈。
pub fn LayerStack::new() -> LayerStack {
  { layers: [], tags: [], global_mask: b"", group_stack: [], }
}

///|
/// 开始一个图层组：写入底部的组边界标记。
///
/// 分组在文件里由两条记录夹住子层，先在底部写类型 3 的边界，
/// 再在 `end_group` 写类型 1 / 2 的组头。
pub fn LayerStack::begin_group(
  self : LayerStack,
  name : String,
  open : Bool,
) -> Unit {
  self.group_stack.push((name, open))
  let marker = LayerSpec::new("", 0, 0, 0, 0)
  marker.set_group(@spec.section_divider_bounding)
  self.add(marker)
}

///|
/// 结束最近的图层组：写入顶部的组头记录（携带组名与展开状态）。
pub fn LayerStack::end_group(self : LayerStack) -> Unit {
  match self.group_stack.pop() {
    None => ()
    Some(state) => {
      let header = LayerSpec::new(state.0, 0, 0, 0, 0)
      header.set_group(
        if state.1 {
          @spec.section_divider_open_folder
        } else {
          @spec.section_divider_closed_folder
        },
      )
      header.set_blend("pass")
      self.add(header)
    }
  }
}

///|
/// 追加图层，顺序即文件顺序（自下而上）。
pub fn LayerStack::add(self : LayerStack, layer : LayerSpec) -> Unit {
  self.layers.push(layer)
}

///|
/// 追加 Layer and Mask 级别的附加信息块。
pub fn LayerStack::add_tag(
  self : LayerStack,
  key : String,
  data : Bytes,
) -> Unit {
  self.tags.push((key, data))
}

///|
/// 序列化成 Layer and Mask 分区**内容**（不含外层长度字段）。
pub fn LayerStack::to_bytes(self : LayerStack, is_psb : Bool) -> Bytes {
  let records = @io.Writer::new()
  let channel_data = @io.Writer::new()
  for layer in self.layers {
    records.write_bytes(layer_record_of(layer, is_psb))
    for channel in layer.channels {
      channel_data.write_bytes(channel.1)
    }
  }
  let body = @io.Writer::new()
  body.write_i16_be(self.layers.length())
  body.write_bytes(records.to_bytes())
  body.write_bytes(channel_data.to_bytes())
  pad4(body)
  let out = @io.Writer::new()
  write_length(out, body.length().to_int64(), is_psb)
  out.write_bytes(body.to_bytes())
  out.write_u32_be(0L)
  out.write_bytes(tagged_blocks_bytes(self.tags, is_psb, 4))
  out.to_bytes()
}

///|
/// 新建文档。`layer_and_mask` 传 `None` 表示没有图层分区。
pub fn Document::new(
  header : @header.FileHeader,
  color_mode_data : Bytes,
  resources : Array[@resource.ImageResource],
  layer_and_mask : Bytes?,
  image_data : Bytes,
) -> Document {
  { header, color_mode_data, resources, layer_and_mask, image_data, }
}

///|
/// 序列化整个文件。
pub fn Document::to_bytes(self : Document) -> Bytes {
  let w = @io.Writer::new()
  w.write_bytes(self.header.write())
  w.write_u32_be_i32(self.color_mode_data.length())
  w.write_bytes(self.color_mode_data)
  let resources = resources_bytes(self.resources)
  w.write_u32_be_i32(resources.length())
  w.write_bytes(resources)
  match self.layer_and_mask {
    None => write_length(w, 0L, self.header.is_psb())
    Some(content) => {
      write_length(w, content.length().to_int64(), self.header.is_psb())
      w.write_bytes(content)
    }
  }
  w.write_bytes(self.image_data)
  w.to_bytes()
}

///|
/// 把解析出的 Layer and Mask 重新序列化（供往返校验使用）。
///
/// 若图层数据原本在 `Lr16` / `Lr32` 里（`is_from_layer_tag`），主 Layer Info
/// 保持为空，避免与附加块里的副本重复。
pub fn write_layer_and_mask(
  lam : @layer.LayerAndMask,
  is_psb : Bool,
) -> Result[Bytes, @error.PsdError] {
  let out = @io.Writer::new()
  if lam.is_from_layer_tag() {
    write_length(out, 0L, is_psb)
  } else {
    let info = match write_layer_info(lam.layer_info(), is_psb) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    out.write_bytes(info)
  }
  let mask = lam.global_mask()
  out.write_u32_be(mask.raw.length().to_int64())
  out.write_bytes(mask.raw)
  // Layer and Mask 级别的附加块按 4 字节补齐（psd-tools 读取时 padding=4）。
  out.write_bytes(tagged_blocks_of(lam.additional_blocks().items(), is_psb, 4))
  Ok(out.to_bytes())
}

///|
/// 序列化 Layer Info（含外层长度字段）。
pub fn write_layer_info(
  info : @layer.LayerInfo,
  is_psb : Bool,
) -> Result[Bytes, @error.PsdError] {
  let records = @io.Writer::new()
  let data = @io.Writer::new()
  for record in info.layers() {
    records.write_bytes(parsed_record_bytes(record, is_psb))
    for channel in record.channels() {
      let bytes = match info.channel_data(channel) {
        Some(b) => b
        None =>
          return Err(
            @error.PsdError::Malformed(
              "layer channel data missing at offset \{channel.data_offset()}",
            ),
          )
      }
      data.write_bytes(bytes)
    }
  }
  let body = @io.Writer::new()
  body.write_i16_be(info.raw_layer_count())
  body.write_bytes(records.to_bytes())
  body.write_bytes(data.to_bytes())
  pad4(body)
  let out = @io.Writer::new()
  write_length(out, body.length().to_int64(), is_psb)
  out.write_bytes(body.to_bytes())
  Ok(out.to_bytes())
}

///|
/// 序列化一组图像资源块。
pub fn resources_bytes(items : Array[@resource.ImageResource]) -> Bytes {
  let w = @io.Writer::new()
  for item in items {
    w.write_bytes(item.signature)
    w.write_u16_be(item.id)
    w.write_pascal_string(item.name)
    w.write_u32_be_i32(item.data.length())
    w.write_bytes(item.data)
    if item.data.length() % 2 == 1 {
      w.write_u8(0)
    }
  }
  w.to_bytes()
}

///|
/// 把 RGBA8 拆成 R/G/B/A 四个平面。
pub fn split_rgba8(rgba : Bytes, width : Int32, height : Int32) -> Array[Bytes] {
  let count = width * height
  [
    rgba_plane(rgba, count, 0),
    rgba_plane(rgba, count, 1),
    rgba_plane(rgba, count, 2),
    rgba_plane(rgba, count, 3),
  ]
}

///|
/// 取 RGBA 交错数据里固定偏移的单通道平面。
fn rgba_plane(rgba : Bytes, count : Int32, offset : Int32) -> Bytes {
  let plane : Array[Byte] = []
  for i in 0..<count {
    plane.push(rgba[i * 4 + offset])
  }
  Bytes::from_array(plane)
}

///|
/// 生成合并图像数据：2 字节 Raw 方式 + 各通道平面顺序拼接。
pub fn raw_image_data(channels : Array[Bytes]) -> Bytes {
  let w = @io.Writer::new()
  w.write_u16_be(0)
  for plane in channels {
    w.write_bytes(plane)
  }
  w.to_bytes()
}

///|
/// 由 `LayerSpec` 生成一条图层记录（不含通道数据）。
fn layer_record_of(layer : LayerSpec, is_psb : Bool) -> Bytes {
  let w = @io.Writer::new()
  w.write_u32_be_i32(layer.rect.top())
  w.write_u32_be_i32(layer.rect.left())
  w.write_u32_be_i32(layer.rect.bottom())
  w.write_u32_be_i32(layer.rect.right())
  w.write_u16_be(layer.channels.length())
  for channel in layer.channels {
    w.write_i16_be(channel.0)
    if is_psb {
      w.write_u64_be(channel.1.length().to_int64())
    } else {
      w.write_u32_be_i32(channel.1.length())
    }
  }
  w.write_bytes(@spec.signature_resource)
  w.write_bytes(fourcc(layer.blend_key))
  w.write_u8(layer.opacity)
  w.write_u8(layer.clipping)
  w.write_u8(layer.flags)
  w.write_u8(0)
  let extra = @io.Writer::new()
  extra.write_u32_be_i32(layer.mask_data.length())
  extra.write_bytes(layer.mask_data)
  extra.write_u32_be_i32(layer.blending_ranges.length())
  extra.write_bytes(layer.blending_ranges)
  write_layer_name(extra, layer.name)
  // 图层记录内的附加块不补齐（psd-tools 读取时 padding=1）。
  extra.write_bytes(tagged_blocks_bytes(layer.tags, is_psb, 0))
  w.write_u32_be_i32(extra.length())
  w.write_bytes(extra.to_bytes())
  w.to_bytes()
}

///|
/// 序列化解析得到的图层记录，通道长度保持原值（通道数据另行写出）。
fn parsed_record_bytes(record : @layer.LayerRecord, is_psb : Bool) -> Bytes {
  let w = @io.Writer::new()
  let rect = record.rect()
  w.write_u32_be_i32(rect.top())
  w.write_u32_be_i32(rect.left())
  w.write_u32_be_i32(rect.bottom())
  w.write_u32_be_i32(rect.right())
  w.write_u16_be(record.channels().length())
  for channel in record.channels() {
    w.write_i16_be(channel.id())
    if is_psb {
      w.write_u64_be(channel.data_length())
    } else {
      w.write_u32_be_i32(channel.data_length().to_int())
    }
  }
  w.write_bytes(record.blend_signature())
  w.write_bytes(fourcc(record.blend_key()))
  w.write_u8(record.opacity())
  w.write_u8(record.clipping())
  w.write_u8(record.flags())
  w.write_u8(record.filler())
  let extra = @io.Writer::new()
  extra.write_u32_be_i32(record.mask_data().length())
  extra.write_bytes(record.mask_data())
  extra.write_u32_be_i32(record.blending_ranges().length())
  extra.write_bytes(record.blending_ranges())
  write_layer_name(extra, record.name())
  extra.write_bytes(tagged_blocks_of(record.tagged_blocks(), is_psb, 0))
  extra.write_bytes(record.extra_trailing())
  w.write_u32_be_i32(extra.length())
  w.write_bytes(extra.to_bytes())
  w.to_bytes()
}

///|
/// 序列化一组新建附加信息块，每块补齐到 4 字节。
fn tagged_blocks_bytes(
  tags : Array[(String, Bytes)],
  is_psb : Bool,
  padding : Int32,
) -> Bytes {
  let w = @io.Writer::new()
  for tag in tags {
    write_tagged_block(
      w,
      @spec.signature_resource,
      tag.0,
      tag.1,
      is_psb,
      padding,
    )
  }
  w.to_bytes()
}

///|
/// 序列化解析出的附加信息块，保留原签名。
fn tagged_blocks_of(
  blocks : Array[@layer.TaggedBlock],
  is_psb : Bool,
  padding : Int32,
) -> Bytes {
  let w = @io.Writer::new()
  for block in blocks {
    write_tagged_block(
      w,
      block.signature(),
      block.key(),
      block.data(),
      is_psb,
      padding,
    )
  }
  w.to_bytes()
}

///|
/// 写一个附加信息块：签名 + tag + 长度 + 数据 + 对齐。
///
/// 对齐宽度取决于所在位置：图层记录内的块不补齐（psd-tools 用 padding=1），
/// Layer and Mask 级别的块补到 4 字节。`luni` 等偶数长度数据若在记录内被多补
/// 2 个 0，后续 `lsct` 签名就会错位。
fn write_tagged_block(
  w : @io.Writer,
  signature : Bytes,
  key : String,
  data : Bytes,
  is_psb : Bool,
  padding : Int32,
) -> Unit {
  w.write_bytes(signature)
  w.write_bytes(fourcc(key))
  let width = @spec.tagged_block_length_width(key, is_psb)
  if width == 8 {
    w.write_u64_be(data.length().to_int64())
  } else {
    w.write_u32_be_i32(data.length())
  }
  w.write_bytes(data)
  if padding == 4 {
    pad4(w)
  }
}

///|
/// 图层名：1 字节长度 + Latin-1 + 补齐到 4 字节。
fn write_layer_name(w : @io.Writer, name : String) -> Unit {
  let raw = @io.string_to_latin1(name)
  let len = if raw.length() > 255 { 255 } else { raw.length() }
  w.write_u8(len)
  for i in 0..<len {
    w.write_u8(raw[i].to_int())
  }
  let mut total = 1 + len
  while total % 4 != 0 {
    w.write_u8(0)
    total += 1
  }
}

///|
/// 4 字符键：不足补空格，超出截断。
fn fourcc(key : String) -> Bytes {
  let raw = @io.string_to_latin1(key)
  let w = @io.Writer::new()
  for i in 0..<4 {
    if i < raw.length() {
      w.write_u8(raw[i].to_int())
    } else {
      w.write_u8(32)
    }
  }
  w.to_bytes()
}

///|
/// 写 4 或 8 字节长度字段。
fn write_length(w : @io.Writer, value : Int64, is_psb : Bool) -> Unit {
  if is_psb {
    w.write_u64_be(value)
  } else {
    w.write_u32_be(value)
  }
}

///|
/// 把写入器当前内容补齐到 4 字节。
fn pad4(w : @io.Writer) -> Unit {
  while w.length() % 4 != 0 {
    w.write_u8(0)
  }
}
