///|
/// 图层蒙版数据。
///
/// `LayerRecord.mask_data` 是去掉 4 字节长度字段后的内容，布局为：
///
/// ```text
/// 矩形(16) | 默认颜色(1) | 标志位(1)
/// | [带真实蒙版通道且长度足够] 真实标志(1) + 真实背景(1) + 真实矩形(16)
/// | [flags & 0x10] 参数位(1) + 可选密度/羽化字段
/// ```
///
/// 两个可选块的判定方式不同，这一点容易记错：
///
/// 1. **真实蒙版头**由图层是否带 `-3`（真实用户蒙版）通道决定，而不是由
///    标志位决定；长度不足 36 字节时按无真实头处理，避免把参数块误读成矩形。
/// 2. **参数块**由标志位 bit 4（0x10）触发。参数位自身又是位掩码，后续字段
///    长度不固定，所以只在这里消费掉，密度与羽化留给 S4。
pub struct LayerMask {
  rect : LayerRect
  default_color : Int32
  flags : Int32
  real_rect : LayerRect?
  real_flags : Int32?
  real_default_color : Int32?
  parameters : Int32?
  trailing : Bytes
}

///|
/// 解析一段蒙版数据。长度不足基本头部（18 字节）时返回 `None`。
pub fn LayerMask::parse(data : Bytes) -> LayerMask? {
  parse_mask(data, None)
}

///|
/// 带真实蒙版通道线索的解析。`has_real_channel` 为 `None` 时按长度猜测。
fn parse_mask(data : Bytes, has_real_channel : Bool?) -> LayerMask? {
  if data.length() < 18 {
    return None
  }
  let cur = @io.Reader::new(data)
  let rect = match parse_rect(cur) {
    None => return None
    Some(r) => r
  }
  let default_color = match cur.read_u8_int() {
    None => return None
    Some(v) => v
  }
  let flags = match cur.read_u8_int() {
    None => return None
    Some(v) => v
  }
  let read_real = match has_real_channel {
    Some(has) => has && data.length() >= 36
    None => data.length() >= 36
  }
  let mut real_rect : LayerRect? = None
  let mut real_flags : Int32? = None
  let mut real_default_color : Int32? = None
  if read_real && cur.remaining() >= 18 {
    // 真实标志与真实背景色各 1 字节，随后才是真实矩形。
    real_flags = cur.read_u8_int()
    real_default_color = cur.read_u8_int()
    real_rect = parse_rect(cur)
  }
  let mut parameters : Int32? = None
  if (flags & @spec.mask_flag_parameters_applied) != 0 && cur.remaining() >= 1 {
    parameters = cur.read_u8_int()
    // 参数位是位掩码：1/4 各 1 字节，2/8 各 8 字节（double）。
    match parameters {
      Some(bits) => {
        if (bits & 0x01) != 0 {
          let _ = cur.read_bytes(1)
        }
        if (bits & 0x02) != 0 {
          let _ = cur.read_bytes(8)
        }
        if (bits & 0x04) != 0 {
          let _ = cur.read_bytes(1)
        }
        if (bits & 0x08) != 0 {
          let _ = cur.read_bytes(8)
        }
      }
      None => ()
    }
  }
  Some({
    rect,
    default_color,
    flags,
    real_rect,
    real_flags,
    real_default_color,
    parameters,
    trailing: cur.rest(),
  })
}

///|
/// 蒙版矩形。
pub fn LayerMask::rect(self : LayerMask) -> LayerRect {
  self.rect
}

///|
/// 默认颜色，通常为 0 或 255。
pub fn LayerMask::default_color(self : LayerMask) -> Int32 {
  self.default_color
}

///|
/// 原始标志位。
pub fn LayerMask::flags(self : LayerMask) -> Int32 {
  self.flags
}

///|
/// 蒙版位置是否相对图层（bit 0）。
pub fn LayerMask::is_relative(self : LayerMask) -> Bool {
  (self.flags & @spec.mask_flag_relative) != 0
}

///|
/// 蒙版是否被禁用（bit 1）。
pub fn LayerMask::is_disabled(self : LayerMask) -> Bool {
  (self.flags & @spec.mask_flag_disabled) != 0
}

///|
/// 蒙版是否反相（bit 2）。
pub fn LayerMask::is_inverted(self : LayerMask) -> Bool {
  (self.flags & @spec.mask_flag_inverted) != 0
}

///|
/// 蒙版是否来自渲染的其他数据（bit 3）。
pub fn LayerMask::is_from_rendering(self : LayerMask) -> Bool {
  (self.flags & @spec.mask_flag_from_rendering) != 0
}

///|
/// 是否带参数块（bit 4）。
pub fn LayerMask::has_parameters(self : LayerMask) -> Bool {
  (self.flags & @spec.mask_flag_parameters_applied) != 0
}

///|
/// 真实用户蒙版矩形。没有该块时返回 `None`。
pub fn LayerMask::real_rect(self : LayerMask) -> LayerRect? {
  self.real_rect
}

///|
/// 真实用户蒙版的标志位。没有该块时返回 `None`。
pub fn LayerMask::real_flags(self : LayerMask) -> Int32? {
  self.real_flags
}

///|
/// 真实用户蒙版的默认颜色。没有该块时返回 `None`。
pub fn LayerMask::real_default_color(self : LayerMask) -> Int32? {
  self.real_default_color
}

///|
/// 是否应使用 `-3` 真实用户蒙版。
///
/// 按规范，真实蒙版头存在还不够：只有真实标志的 `parameters_applied`
/// （bit 4）置位时，`-3` 通道与真实矩形才有效；否则必须使用 `-2` 用户蒙版
/// 及其矩形。实测语料里带 `-3` 通道的文件该位普遍为 0。
pub fn LayerMask::uses_real_mask(self : LayerMask) -> Bool {
  match self.real_flags {
    Some(flags) => (flags & @spec.mask_flag_parameters_applied) != 0
    None => false
  }
}

///|
/// 参数位掩码。没有参数块时返回 `None`。
pub fn LayerMask::parameters(self : LayerMask) -> Int32? {
  self.parameters
}

///|
/// 未参与解析的残余字节。
pub fn LayerMask::trailing(self : LayerMask) -> Bytes {
  self.trailing
}

///|
/// 一行摘要：矩形、默认颜色与状态。
pub fn LayerMask::describe(self : LayerMask) -> String {
  let state = if self.is_disabled() {
    ", disabled"
  } else if self.is_inverted() {
    ", inverted"
  } else {
    ""
  }
  "\{self.rect.describe()}, default \{self.default_color}\{state}"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for LayerMask with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 解析该图层的蒙版结构。没有蒙版或结构非法时返回 `None`。
pub fn LayerRecord::mask(self : LayerRecord) -> LayerMask? {
  let mut has_real_channel = false
  for channel in self.channels {
    if channel.id == @spec.channel_id_real_mask {
      has_real_channel = true
    }
  }
  parse_mask(self.mask_data, Some(has_real_channel))
}
