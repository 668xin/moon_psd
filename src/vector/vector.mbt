///|
/// 矢量蒙版（`vmsk`）路径解析。
///
/// 路径记录固定 26 字节：选择子 u16 + 24 字节负载。
/// 坐标是 8.24 定点数（`值 / 16777216`），顺序为 (y, x)。
///
/// 选择子：
/// - 0 闭合子路径长度头，1/2 闭合节点（链接/非链接）
/// - 3 开放子路径长度头，4/5 开放节点
/// - 6 填充规则、7 剪贴板、8 初始填充规则

///|
/// 一个控制点（相对坐标）。
pub struct VectorPoint {
  y : Double
  x : Double
}

///|
/// 贝塞尔节点：前控制点、锚点、后控制点。
pub struct VectorKnot {
  preceding : VectorPoint
  anchor : VectorPoint
  following : VectorPoint
}

///|
/// 一条子路径。
pub struct VectorSubpath {
  operation : Int32
  index : Int32
  closed : Bool
  knots : Array[VectorKnot]
}

///|
/// 矢量蒙版路径。
pub struct VectorPath {
  flags : Int32
  initial_fill : Int32
  subpaths : Array[VectorSubpath]
}

///|
/// 解析 `vmsk` 块的数据部分。
pub fn VectorPath::parse(data : Bytes) -> Result[VectorPath, @error.PsdError] {
  let cur = @io.Reader::new(data)
  let version = match cur.read_u32_be_i32() {
    None => return Err(fail("缺版本号"))
    Some(v) => v
  }
  if version != 3 {
    return Err(@error.PsdError::UnsupportedVersion(version))
  }
  let flags = match cur.read_u32_be_i32() {
    None => return Err(fail("缺标志位"))
    Some(v) => v
  }
  let subpaths : Array[VectorSubpath] = []
  let mut initial_fill = 0
  while cur.remaining() >= 26 {
    let selector = match cur.read_u16_be() {
      None => return Err(fail("缺选择子"))
      Some(v) => v
    }
    match selector {
      0 | 3 => {
        let count = match cur.read_u16_be() {
          None => return Err(fail("缺节点数"))
          Some(v) => v
        }
        let operation = match cur.read_i16_be() {
          None => return Err(fail("缺路径运算"))
          Some(v) => v
        }
        // unknown1 (u16)、unknown2 (u32)
        if !cur.skip(6) {
          return Err(fail("子路径头越界"))
        }
        let index = match cur.read_u32_be_i32() {
          None => return Err(fail("缺路径索引"))
          Some(v) => v
        }
        if !cur.skip(10) {
          return Err(fail("子路径头越界"))
        }
        let knots : Array[VectorKnot] = []
        for _ in 0..<count {
          let knot_selector = match cur.read_u16_be() {
            None => return Err(fail("缺节点选择子"))
            Some(v) => v
          }
          if knot_selector != 1 &&
            knot_selector != 2 &&
            knot_selector != 4 &&
            knot_selector != 5 {
            return Err(fail("节点选择子异常 \{knot_selector}"))
          }
          let knot = match read_knot(cur) {
            Ok(v) => v
            Err(e) => return Err(e)
          }
          knots.push(knot)
        }
        subpaths.push({ operation, index, closed: selector == 0, knots, })
      }
      1 | 2 | 4 | 5 => return Err(fail("节点记录缺少子路径头"))
      6 => if !cur.skip(24) { return Err(fail("填充规则记录越界")) }
      7 => if !cur.skip(24) { return Err(fail("剪贴板记录越界")) }
      8 => {
        initial_fill = match cur.read_u16_be() {
          None => return Err(fail("缺初始填充规则"))
          Some(v) => v
        }
        if !cur.skip(22) {
          return Err(fail("初始填充记录越界"))
        }
      }
      _ => return Err(fail("未知路径选择子 \{selector}"))
    }
  }
  Ok({ flags, initial_fill, subpaths, })
}

///|
/// 从图层记录取矢量蒙版；没有 `vmsk` 块返回 `None`。
pub fn VectorPath::from_record(
  record : @layer.LayerRecord,
) -> Result[VectorPath?, @error.PsdError] {
  match record.find_tag("vmsk") {
    None => Ok(None)
    Some(tag) =>
      match VectorPath::parse(tag.data()) {
        Ok(v) => Ok(Some(v))
        Err(e) => Err(e)
      }
  }
}

///|
/// 是否反转蒙版（标志位 0）。
pub fn VectorPath::inverted(self : VectorPath) -> Bool {
  (self.flags & 1) != 0
}

///|
/// 是否与图层取消链接（标志位 1）。
pub fn VectorPath::unlinked(self : VectorPath) -> Bool {
  (self.flags & 2) != 0
}

///|
/// 是否禁用蒙版（标志位 2）。
pub fn VectorPath::disabled(self : VectorPath) -> Bool {
  (self.flags & 4) != 0
}

///|
/// 初始填充规则（1 表示从全填充开始）。
pub fn VectorPath::initial_fill(self : VectorPath) -> Int32 {
  self.initial_fill
}

///|
/// 所有子路径。
pub fn VectorPath::subpaths(self : VectorPath) -> Array[VectorSubpath] {
  self.subpaths
}

///|
/// 子路径是否闭合。
pub fn VectorSubpath::closed(self : VectorSubpath) -> Bool {
  self.closed
}

///|
/// 多条子路径的组合方式：1 并集、2 差集、3 交集、0 异或。
pub fn VectorSubpath::operation(self : VectorSubpath) -> Int32 {
  self.operation
}

///|
/// 原始对象索引。
pub fn VectorSubpath::index(self : VectorSubpath) -> Int32 {
  self.index
}

///|
/// 子路径的所有贝塞尔节点。
pub fn VectorSubpath::knots(self : VectorSubpath) -> Array[VectorKnot] {
  self.knots
}

///|
/// 解析 `vscg`（矢量描边设置）。它本身是描述符，不含贝塞尔节点，
/// 节点在 `vmsk` 里；这里返回描边描述符供上层取颜色、线宽等。
pub fn vector_stroke(
  data : Bytes,
) -> Result[@descriptor.Descriptor, @error.PsdError] {
  if data.length() < 8 {
    return Err(fail("vscg 过短"))
  }
  @descriptor.Descriptor::parse_at(data, 8)
}

///|
/// 从图层记录取矢量描边描述符。
pub fn vector_stroke_of(
  record : @layer.LayerRecord,
) -> Result[@descriptor.Descriptor?, @error.PsdError] {
  match record.find_tag("vscg") {
    None => Ok(None)
    Some(tag) =>
      match vector_stroke(tag.data()) {
        Ok(v) => Ok(Some(v))
        Err(e) => Err(e)
      }
  }
}

///|
/// 读一个贝塞尔节点：3 个 (y, x) 定点坐标，共 24 字节。
fn read_knot(cur : @io.Reader) -> Result[VectorKnot, @error.PsdError] {
  let values : Array[Double] = []
  for _ in 0..<6 {
    match cur.read_i32_be() {
      None => return Err(fail("节点越界"))
      Some(v) => values.push(v.to_double() / 16_777_216.0)
    }
  }
  Ok({
    preceding: { y: values[0], x: values[1], },
    anchor: { y: values[2], x: values[3], },
    following: { y: values[4], x: values[5], },
  })
}

///|
fn fail(message : String) -> @error.PsdError {
  @error.PsdError::Malformed("vector: \{message}")
}
