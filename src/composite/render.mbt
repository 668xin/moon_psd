///|
/// 合成管线：把图层树压成一张画布。
///
/// - 自下而上叠加，文件顺序即叠放顺序；
/// - 隐藏图层、像素数据与内容无关的图层（调整层 / 文字层占位）跳过；
/// - 每层先乘不透明度，再乘蒙版（蒙版已在 `LayerPixels::decode` 里接入）；
/// - 剪贴层只在基底图层的透明度范围内生效；
/// - 图层组默认隔离，`Pass Through` 组且不透明度为 255 时直接合到父级；
/// - 画布外的像素直接裁掉。
///
/// 已知简化（写进 README 与格式笔记）：调整层与文字层不做效果渲染；
/// 图层组蒙版只给警告；`Mtrn` / `Mt16` / `Mt32` 属于合并结果，不参与逐层合成。

///|
/// 合成参数。
pub struct CompositeOptions {
  max_pixels : Int32
}

///|
/// 默认参数：画布像素上限 4,194,304（2048 × 2048）。
///
/// 合成需要为每个像素保留 4 个 `Double`，画布过大时宁可报错也不要
/// 在宿主环境里把内存吃光。
pub fn CompositeOptions::default() -> CompositeOptions {
  { max_pixels: 4194304, }
}

///|
/// 合成结果。
pub struct CompositeResult {
  canvas : Canvas
  drawn_layers : Int32
  skipped_layers : Int32
  warnings : Array[String]
}

///|
/// 合成后的画布。
pub fn CompositeResult::canvas(self : CompositeResult) -> Canvas {
  self.canvas
}

///|
/// 参与合成的图层数。
pub fn CompositeResult::drawn_layers(self : CompositeResult) -> Int32 {
  self.drawn_layers
}

///|
/// 诊断信息：图层组蒙版未参与、单层解码失败、分组标记不配对等。
pub fn CompositeResult::warnings(self : CompositeResult) -> Array[String] {
  self.warnings
}

///|
/// 剪贴基底的状态。
///
/// 三种状态必须分开：没有基底时剪贴层当普通层画，基底被隐藏时剪贴层
/// 应当整层消失，有基底时按基底透明度裁剪。
priv enum ClipBase {
  NoBase
  Mask(Bytes)
  Hidden
}

///|
/// 遍历过程中的可变状态。
priv struct RenderState {
  info : @layer.LayerInfo
  depth : @spec.Depth
  is_psb : Bool
  max_pixels : Int32
  mut drawn : Int32
  mut skipped : Int32
  warnings : Array[String]
}

///|
/// 合成整份文档的图层。
pub fn composite(
  info : @layer.LayerInfo,
  width : Int32,
  height : Int32,
  depth : @spec.Depth,
  is_psb : Bool,
  options : CompositeOptions,
) -> Result[CompositeResult, @error.PsdError] {
  if width <= 0 || height <= 0 {
    return Err(
      @error.PsdError::Malformed("canvas: invalid size \{width}×\{height}"),
    )
  }
  let total = width.to_int64() * height.to_int64()
  if total > options.max_pixels.to_int64() {
    return Err(
      @error.PsdError::Malformed(
        "canvas: \{width}×\{height} exceeds the pixel limit \{options.max_pixels}",
      ),
    )
  }
  let tree = @layer.LayerTree::build(info.layers())
  let canvas = Canvas::new(width, height)
  let state : RenderState = {
    info,
    depth,
    is_psb,
    max_pixels: options.max_pixels,
    drawn: 0,
    skipped: 0,
    warnings: [],
  }
  for diagnostic in tree.diagnostics() {
    state.warnings.push(diagnostic)
  }
  render_nodes(tree.roots(), canvas, state)
  if state.drawn == 0 {
    // 空画布是最容易被误判成「库坏了」的结果，明确说清原因。
    state.warnings.push(
      if info.layers().length() == 0 {
        "合成: 文件没有图层记录，画布保持全透明；需要合并图像请读 Image Data 分区"
      } else {
        "合成: 没有任何图层参与合成，画布保持全透明"
      },
    )
  }
  Ok({
    canvas,
    drawn_layers: state.drawn,
    skipped_layers: state.skipped,
    warnings: state.warnings,
  })
}

///|
/// 递归渲染一组兄弟节点。
///
/// 兄弟列表内部维护剪贴基底；下钻到组时由组自己开新的基底，
/// 因此剪贴关系不会跨组传播。
fn render_nodes(
  nodes : Array[@layer.LayerNode],
  target : Canvas,
  state : RenderState,
) -> Unit {
  let mut base : ClipBase = ClipBase::NoBase
  for node in nodes {
    let record = node.record()
    if !record.is_visible() {
      state.skipped = state.skipped + 1
      if !node.is_group() && !record.is_clipping() {
        base = ClipBase::Hidden
      }
      continue
    }
    if node.is_group() {
      base = render_group(node, target, state)
      continue
    }
    if record.is_pixel_data_irrelevant() {
      state.skipped = state.skipped + 1
      if !record.is_clipping() {
        base = ClipBase::Hidden
      }
      continue
    }
    let pixels = match
      LayerPixels::decode(
        state.info,
        record,
        state.depth,
        state.is_psb,
        state.max_pixels,
      ) {
      Err(e) => {
        state.warnings.push(
          "图层 '\{record.display_name()}' 解码失败：\{e}",
        )
        state.skipped = state.skipped + 1
        if !record.is_clipping() {
          base = ClipBase::Hidden
        }
        continue
      }
      Ok(None) => {
        state.skipped = state.skipped + 1
        if !record.is_clipping() {
          base = ClipBase::Hidden
        }
        continue
      }
      Ok(Some(p)) => p
    }
    let mode = @spec.BlendMode::from_key(record.blend_key())
    let opacity = record.opacity().to_double() / 255.0
    if record.is_clipping() {
      match base {
        ClipBase::NoBase => {
          // 没有可依附的基底时，Photoshop 会把剪贴层当普通层画。
          let _ = target.draw_layer(pixels, mode, opacity)
        }
        ClipBase::Mask(clip) => {
          let _ = target.draw_layer_clipped(pixels, mode, opacity, clip)
        }
        ClipBase::Hidden => {
          state.skipped = state.skipped + 1
          continue
        }
      }
    } else {
      let _ = target.draw_layer(pixels, mode, opacity)
      base = ClipBase::Mask(layer_alpha_bytes(target, pixels))
    }
    state.drawn = state.drawn + 1
  }
}

///|
/// 渲染一个组，返回它在父级留下的剪贴基底。
fn render_group(
  node : @layer.LayerNode,
  target : Canvas,
  state : RenderState,
) -> ClipBase {
  let record = node.record()
  let mode = @spec.BlendMode::from_key(record.blend_key())
  if record.has_mask() {
    state.warnings.push(
      "图层组 '\{record.display_name()}' 的蒙版未参与合成",
    )
  }
  if mode.is_pass_through() && record.opacity() == 255 {
    render_nodes(node.children(), target, state)
    return ClipBase::NoBase
  }
  let group = Canvas::new(target.width(), target.height())
  render_nodes(node.children(), group, state)
  let opacity = record.opacity().to_double() / 255.0
  let _ = target.blend_from(group, mode, opacity)
  ClipBase::Mask(group.alpha_bytes())
}

///|
/// 把一层自身的透明度铺到整张画布坐标系，作为剪贴蒙版。
///
/// 注意用的是**图层自己的**透明度，而不是画布当前结果：剪贴只认基底层的
/// 内容，不认它下面已经合成好的像素。
fn layer_alpha_bytes(target : Canvas, layer : LayerPixels) -> Bytes {
  let writer = @io.Writer::new()
  let rect = layer.rect
  for y in 0..<target.height() {
    for x in 0..<target.width() {
      let row = y - rect.top()
      let col = x - rect.left()
      let alpha = if row >= 0 &&
        row < layer.height &&
        col >= 0 &&
        col < layer.width {
        layer.a[row * layer.width + col]
      } else {
        0.0
      }
      writer.write_u8(round_byte(alpha))
    }
  }
  writer.to_bytes()
}
