///|
/// 全局图层蒙版信息。
///
/// ```text
/// 长度(4) | 叠加颜色空间(2) | 4 × 颜色分量(2) | 不透明度(2) | 类型(1) | 填充
/// ```
///
/// 很多文件把这个块写成 0 长度（表示没有全局蒙版），也有文件直接省略它、
/// 让附加信息块紧跟在 Layer Info 之后。解析器必须先看下一个 4 字节是不是
/// `8BIM` / `8B64`，再决定要不要读长度字段。
///
/// 头部字段解析失败时不报错：整块保留原始字节，交给上层显示，
/// 避免一个非关键的蒙版设置让整个文件打不开。
pub struct GlobalLayerMaskInfo {
  overlay_color_space : Int32
  color_components : Array[Int32]
  opacity : Int32
  kind : Int32
  raw : Bytes
  trailing : Bytes
}

///|
/// 空全局蒙版。
pub fn GlobalLayerMaskInfo::empty() -> GlobalLayerMaskInfo {
  {
    overlay_color_space: 0,
    color_components: [],
    opacity: 0,
    kind: 0,
    raw: b"",
    trailing: b"",
  }
}

///|
/// 解析全局蒙版块内容（不含外层长度字段）。
pub fn GlobalLayerMaskInfo::parse(data : Bytes) -> GlobalLayerMaskInfo {
  if data.length() == 0 {
    return GlobalLayerMaskInfo::empty()
  }
  let cur = @io.Reader::new(data)
  let color_space = match cur.read_u16_be() {
    None =>
      return {
        overlay_color_space: 0,
        color_components: [],
        opacity: 0,
        kind: 0,
        raw: data,
        trailing: b"",
      }
    Some(v) => v
  }
  let components : Array[Int32] = []
  for _ in 0..<4 {
    match cur.read_u16_be() {
      None =>
        return {
          overlay_color_space: color_space,
          color_components: components,
          opacity: 0,
          kind: 0,
          raw: data,
          trailing: b"",
        }
      Some(v) => components.push(v)
    }
  }
  let opacity = match cur.read_u16_be() {
    None => 0
    Some(v) => v
  }
  let kind = match cur.read_u8_int() {
    None => 0
    Some(v) => v
  }
  {
    overlay_color_space: color_space,
    color_components: components,
    opacity,
    kind,
    raw: data,
    trailing: cur.rest(),
  }
}

///|
/// 是否存在全局蒙版数据。
pub fn GlobalLayerMaskInfo::is_present(self : GlobalLayerMaskInfo) -> Bool {
  self.raw.length() > 0
}

///|
/// 叠加颜色空间。
pub fn GlobalLayerMaskInfo::overlay_color_space(
  self : GlobalLayerMaskInfo,
) -> Int32 {
  self.overlay_color_space
}

///|
/// 4 个颜色分量。
pub fn GlobalLayerMaskInfo::color_components(
  self : GlobalLayerMaskInfo,
) -> Array[Int32] {
  self.color_components
}

///|
/// 不透明度 0–100。
pub fn GlobalLayerMaskInfo::opacity(self : GlobalLayerMaskInfo) -> Int32 {
  self.opacity
}

///|
/// 蒙版类型。
pub fn GlobalLayerMaskInfo::kind(self : GlobalLayerMaskInfo) -> Int32 {
  self.kind
}

///|
/// 原样字节。
pub fn GlobalLayerMaskInfo::raw(self : GlobalLayerMaskInfo) -> Bytes {
  self.raw
}

///|
/// 头部之后的残余字节。
pub fn GlobalLayerMaskInfo::trailing(self : GlobalLayerMaskInfo) -> Bytes {
  self.trailing
}

///|
/// 一行摘要。
pub fn GlobalLayerMaskInfo::describe(self : GlobalLayerMaskInfo) -> String {
  if !self.is_present() {
    "none"
  } else {
    "color space \{self.overlay_color_space}, opacity \{self.opacity}, kind \{self.kind}"
  }
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for GlobalLayerMaskInfo with fn output(self, logger) {
  logger.write_string(self.describe())
}
