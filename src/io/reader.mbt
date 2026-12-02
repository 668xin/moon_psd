///|
/// 字节读写游标。
///
/// PSD 的所有多字节整数都是**大端**，且大量字段带对齐填充
/// （Pascal 字符串按 4 字节对齐、资源块数据按 2 字节对齐）。
/// 这一层把这些易错细节收拢到一处，上层解析代码不再直接碰下标运算。
///
/// 设计约束：
/// - 所有读操作都做边界检查，越界返回 `None`，绝不 panic；
/// - 游标位置可读，便于把「读错了哪里」定位到具体偏移；
/// - 只处理 `Bytes`，不做文件 IO（文件读写由 CLI 层的 JS 外部函数负责）。

///|
/// 一个大端字节读取游标。
///
/// ```mbt nocheck
/// let cur = Reader::new(b"\x00\x01\x00\x02")
/// inspect(cur.read_u32_be(), content="Some(65538)")
/// ```
pub struct Reader {
  data : Bytes
  mut pos : Int32
}

///|
/// 在给定字节串上创建游标，位置从 0 开始。
pub fn Reader::new(data : Bytes) -> Reader {
  { data, pos: 0, }
}

///|
/// 当前读取位置。
pub fn Reader::position(self : Reader) -> Int32 {
  self.pos
}

///|
/// 底层字节串的总长度。
pub fn Reader::length(self : Reader) -> Int32 {
  self.data.length()
}

///|
/// 剩余未读字节数。
pub fn Reader::remaining(self : Reader) -> Int32 {
  self.length() - self.pos
}

///|
/// 是否已读到末尾。
pub fn Reader::is_eof(self : Reader) -> Bool {
  self.remaining() <= 0
}

///|
/// 从当前位置起是否还有 `n` 个字节可读。
fn Reader::has(self : Reader, n : Int32) -> Bool {
  n >= 0 && self.pos + n <= self.length()
}

///|
/// 读 1 字节无符号整数。越界返回 `None`。
pub fn Reader::read_u8(self : Reader) -> UInt32? {
  if !self.has(1) {
    return None
  }
  let v = self.data[self.pos].to_int() & 0xFF
  self.pos = self.pos + 1
  Some(v.reinterpret_as_uint())
}

///|
/// 读 1 字节并按无符号整数值返回。越界返回 `None`。
///
/// 与 `read_u8` 的区别：返回 `Int32`，适合直接参与算术。
pub fn Reader::read_u8_int(self : Reader) -> Int32? {
  if !self.has(1) {
    return None
  }
  let v = self.data[self.pos].to_int() & 0xFF
  self.pos = self.pos + 1
  Some(v)
}

///|
/// 读 Pascal 字符串：1 字节长度 + 内容，整体（含长度字节）补齐到偶数。
///
/// 两个容易踩的点：
/// - 对齐算的是 **1 + 长度**，不是长度本身。空名占 2 字节（`00 00`）。
/// - 内容是单字节编码，按 Latin-1 解释；按 UTF-8 解码会把高位字节当非法序列。
pub fn Reader::read_pascal_string(self : Reader) -> String? {
  let len = match self.read_u8_int() {
    None => return None
    Some(v) => v
  }
  let body = match self.read_bytes(len) {
    None => return None
    Some(b) => b
  }
  if (1 + len) % 2 == 1 {
    if !self.skip(1) {
      return None
    }
  }
  Some(latin1_to_string(body))
}

///|
/// 读 Pascal 字符串，并按指定对齐宽度补齐。
///
/// 图层的旧式名字按 **4 字节**对齐（资源块名是 2 字节），所以不能复用
/// `read_pascal_string`。补齐按 `1 + 长度` 计算，空名占 4 字节。
///
/// 末尾补齐字节缺失时**不报错**：真实文件里存在最后一个名字刚好顶到
/// 块边界、没写补齐字节的情况，此时能读出名字比整体失败更有价值。
pub fn Reader::read_pascal_string_padded(
  self : Reader,
  align : Int32,
) -> String? {
  let len = match self.read_u8_int() {
    None => return None
    Some(v) => v
  }
  let body = match self.read_bytes(len) {
    None => return None
    Some(b) => b
  }
  if align > 0 {
    let total = 1 + len
    let rem = total % align
    if rem != 0 {
      let _ = self.skip(align - rem)
    }
  }
  Some(latin1_to_string(body))
}

///|
/// 读 Unicode 字符串：4 字节码元计数 + 每个码元 2 字节大端。
///
/// 计数单位是 **UTF-16 码元**，不是字节：`n` 个码元读 `n * 2` 字节。
/// 非 BMP 字符（如 emoji）占 2 个码元，所以不能拿它和字符数划等号。
///
/// 解码用 `decode_lossy`：真实文件里偶有孤立的代理项，
/// 这时替换成 U+FFFD 继续往下走，比整份文件解析失败更有价值。
pub fn Reader::read_unicode_string(self : Reader) -> String? {
  let units = match self.read_u32_be_i32() {
    None => return None
    Some(v) => v
  }
  if units < 0 {
    return None
  }
  let raw = match self.read_bytes(units * 2) {
    None => return None
    Some(b) => b
  }
  Some(@utf16.decode_lossy(raw[:], ignore_bom=true, endianness=@utf16.Big))
}

///|
/// 读 8 字节大端 IEEE-754 双精度浮点。
///
/// 图层变换矩阵（`TySh`）与部分附加块用双精度存坐标，不能用定点数代替。
pub fn Reader::read_f64_be(self : Reader) -> Double? {
  match self.read_u64_be() {
    None => None
    Some(bits) => Some(bits.reinterpret_as_double())
  }
}

///|
/// 读 16.16 定点数（高 16 位整数部分，低 16 位小数部分）。
///
/// 分辨率字段就是这个格式：`0x00480000` 表示 72.0 dpi。
pub fn Reader::read_fixed_16_16(self : Reader) -> Double? {
  match self.read_u32_be() {
    None => None
    Some(v) => Some(v.to_double() / 65536.0)
  }
}

///|
/// 读 2 字节大端无符号整数。
pub fn Reader::read_u16_be(self : Reader) -> Int32? {
  if !self.has(2) {
    return None
  }
  let base = self.pos
  let hi = (self.data[base].to_int() & 0xFF) << 8
  let lo = self.data[base + 1].to_int() & 0xFF
  self.pos = self.pos + 2
  Some(hi | lo)
}

///|
/// 读 2 字节大端**有符号**整数。
///
/// PSD 的图层计数就是这个格式：负数表示首个 Alpha 通道携带透明信息。
pub fn Reader::read_i16_be(self : Reader) -> Int32? {
  match self.read_u16_be() {
    None => None
    Some(v) => Some(if v >= 0x8000 { v - 0x10000 } else { v })
  }
}

///|
/// 读 4 字节大端无符号整数，按 `Int64` 保真返回。
pub fn Reader::read_u32_be(self : Reader) -> Int64? {
  if !self.has(4) {
    return None
  }
  let base = self.pos
  let b0 = (self.data[base].to_int() & 0xFF).to_int64() << 24
  let b1 = (self.data[base + 1].to_int() & 0xFF).to_int64() << 16
  let b2 = (self.data[base + 2].to_int() & 0xFF).to_int64() << 8
  let b3 = (self.data[base + 3].to_int() & 0xFF).to_int64()
  self.pos = self.pos + 4
  Some(b0 | b1 | b2 | b3)
}

///|
/// 读 4 字节大端无符号整数，超出 `Int32` 正数范围时返回 `None`。
///
/// 用于画布尺寸、偏移量等确定不会超过 2 GiB 的字段。
pub fn Reader::read_u32_be_i32(self : Reader) -> Int32? {
  match self.read_u32_be() {
    None => None
    Some(v) => if v > 0x7FFFFFFFL { None } else { Some(v.to_int()) }
  }
}

///|
/// 读 4 字节大端**有符号**整数。
///
/// 图层矩形的 top / left 允许为负（图层超出画布左上角），
/// 不能走 `read_u32_be_i32`——它会把 ≥ 2^31 的值当成越界返回 `None`。
pub fn Reader::read_i32_be(self : Reader) -> Int32? {
  match self.read_u32_be() {
    None => None
    Some(v) =>
      Some(
        if v >= 0x80000000L {
          (v - 0x100000000L).to_int()
        } else {
          v.to_int()
        },
      )
  }
}

///|
/// 读 8 字节大端无符号整数。
///
/// PSB 的长度字段是 8 字节；若按 4 字节读会得到 0。
pub fn Reader::read_u64_be(self : Reader) -> Int64? {
  if !self.has(8) {
    return None
  }
  let hi = self.read_u32_be()
  let lo = self.read_u32_be()
  match (hi, lo) {
    (Some(h), Some(l)) => Some((h << 32) | l)
    _ => None
  }
}

///|
/// 读 `n` 字节原始数据（复制一份独立的 `Bytes`）。越界返回 `None`。
pub fn Reader::read_bytes(self : Reader, n : Int32) -> Bytes? {
  if !self.has(n) {
    return None
  }
  let start = self.pos
  let out = self.data[start:start + n].to_owned()
  self.pos = self.pos + n
  Some(out)
}

///|
/// 跳过 `n` 字节。越界返回 `false`。
pub fn Reader::skip(self : Reader, n : Int32) -> Bool {
  if !self.has(n) {
    return false
  }
  self.pos = self.pos + n
  true
}

///|
/// 前进到下一个 `align` 的整数倍（相对于文件起点）。
///
/// PSD 的 Pascal 字符串按 4 字节对齐，资源块数据按 2 字节对齐。
pub fn Reader::align_to(self : Reader, align : Int32) -> Bool {
  if align <= 0 {
    return false
  }
  let rem = self.pos % align
  if rem == 0 {
    return true
  }
  self.skip(align - rem)
}

///|
/// 读 2 字节大端长度前缀 + 内容，不含对齐处理。
pub fn Reader::read_sized_block(self : Reader) -> Bytes? {
  match self.read_u16_be() {
    None => None
    Some(len) => self.read_bytes(len)
  }
}

///|
/// 读 4 字节大端长度前缀 + 内容。
pub fn Reader::read_sized_block32(self : Reader) -> Bytes? {
  match self.read_u32_be_i32() {
    None => None
    Some(len) => self.read_bytes(len)
  }
}

///|
/// 把游标移动到指定绝对位置。越界返回 `false`。
pub fn Reader::seek(self : Reader, pos : Int32) -> Bool {
  if pos < 0 || pos > self.length() {
    return false
  }
  self.pos = pos
  true
}

///|
/// 从当前位置到末尾的剩余数据（复制）。
pub fn Reader::rest(self : Reader) -> Bytes {
  self.data[self.pos:].to_owned()
}
