///|
/// 图层边界矩形。
///
/// 坐标是**有符号**的：图层可以超出画布左上角，此时 top / left 为负。
/// 用无符号读取会把负坐标变成 40 多亿，后续算宽高时溢出。
pub struct LayerRect {
  top : Int32
  left : Int32
  bottom : Int32
  right : Int32
}

///|
/// 构造一个矩形。
pub fn LayerRect::new(
  top : Int32,
  left : Int32,
  bottom : Int32,
  right : Int32,
) -> LayerRect {
  { top, left, bottom, right, }
}

///|
/// 上边界（行号）。
pub fn LayerRect::top(self : LayerRect) -> Int32 {
  self.top
}

///|
/// 左边界（列号）。
pub fn LayerRect::left(self : LayerRect) -> Int32 {
  self.left
}

///|
/// 下边界（不含）。
pub fn LayerRect::bottom(self : LayerRect) -> Int32 {
  self.bottom
}

///|
/// 右边界（不含）。
pub fn LayerRect::right(self : LayerRect) -> Int32 {
  self.right
}

///|
/// 宽度（列数）。
pub fn LayerRect::width(self : LayerRect) -> Int32 {
  self.right - self.left
}

///|
/// 高度（行数）。
pub fn LayerRect::height(self : LayerRect) -> Int32 {
  self.bottom - self.top
}

///|
/// 是否为空矩形（宽或高不大于 0）。
pub fn LayerRect::is_empty(self : LayerRect) -> Bool {
  self.width() <= 0 || self.height() <= 0
}

///|
/// 一行摘要：`101x55 at (0, 0)`。
pub fn LayerRect::describe(self : LayerRect) -> String {
  "\{self.width()}x\{self.height()} at (\{self.left}, \{self.top})"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for LayerRect with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 从游标读 4 个有符号 32 位整数：top、left、bottom、right。
fn parse_rect(cur : @io.Reader) -> LayerRect? {
  let top = match cur.read_i32_be() {
    None => return None
    Some(v) => v
  }
  let left = match cur.read_i32_be() {
    None => return None
    Some(v) => v
  }
  let bottom = match cur.read_i32_be() {
    None => return None
    Some(v) => v
  }
  let right = match cur.read_i32_be() {
    None => return None
    Some(v) => v
  }
  Some(LayerRect::new(top, left, bottom, right))
}
