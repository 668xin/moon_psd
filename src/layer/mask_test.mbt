///|
/// 图层蒙版结构测试。
///
/// 蒙版数据的可选块判定和规范文字不一致，这里按 psd-tools 的实测行为钉住：
/// 真实蒙版头由 `-3` 通道触发，参数块由标志位 bit 4 触发。

///|
/// 一个 1 字节值。
fn byte(v : Int32) -> Bytes {
  let w = @io.Writer::new()
  w.write_u8(v)
  w.to_bytes()
}

///|
/// 拼一段蒙版数据：矩形 + 默认颜色 + 标志位 + 额外字节。
fn mask_bytes(
  top : Int32,
  left : Int32,
  bottom : Int32,
  right : Int32,
  default_color : Int32,
  flags : Int32,
  extra : Bytes,
) -> Bytes {
  concat([
    u32_bytes(top),
    u32_bytes(left),
    u32_bytes(bottom),
    u32_bytes(right),
    byte(default_color),
    byte(flags),
    extra,
  ])
}

///|
/// 判断 Option 是否为空。避免给 `LayerRect` 之类未派生 `Eq` 的类型引入比较。
fn[T] is_none(value : T?) -> Bool {
  match value {
    None => true
    Some(_) => false
  }
}

///|
/// 解析蒙版并断言成功。
fn expect_mask(data : Bytes) -> @layer.LayerMask {
  match @layer.LayerMask::parse(data) {
    Some(m) => m
    None => abort("expected a valid mask")
  }
}

///|
/// 基本头部：矩形、默认颜色、无标志位、零残余。
test "parse_basic_mask" {
  let mask = expect_mask(mask_bytes(10, 20, 30, 40, 255, 0, b""))
  inspect(mask.rect().top(), content="10")
  inspect(mask.rect().left(), content="20")
  inspect(mask.rect().bottom(), content="30")
  inspect(mask.rect().right(), content="40")
  inspect(mask.rect().width(), content="20")
  inspect(mask.rect().height(), content="20")
  inspect(mask.default_color(), content="255")
  inspect(mask.flags(), content="0")
  inspect(mask.is_relative(), content="false")
  inspect(mask.is_disabled(), content="false")
  inspect(mask.is_inverted(), content="false")
  inspect(mask.is_from_rendering(), content="false")
  inspect(mask.has_parameters(), content="false")
  inspect(is_none(mask.real_rect()), content="true")
  inspect(mask.parameters() == None, content="true")
  inspect(mask.trailing().length(), content="0")
}

///|
/// 四个状态标志位互不干扰。
test "mask_flags" {
  let mask = expect_mask(mask_bytes(0, 0, 1, 1, 0, 0x0F, b""))
  inspect(mask.is_relative(), content="true")
  inspect(mask.is_disabled(), content="true")
  inspect(mask.is_inverted(), content="true")
  inspect(mask.is_from_rendering(), content="true")
  inspect(mask.has_parameters(), content="false")
}

///|
/// 长度不足基本头部时返回 `None`，不猜测。
test "short_mask_is_rejected" {
  let short = concat([
    u32_bytes(0),
    u32_bytes(0),
    u32_bytes(1),
    u32_bytes(1),
    b"\x00",
  ])
  inspect(is_none(@layer.LayerMask::parse(short)), content="true")
}

///|
/// 36 字节的蒙版按真实蒙版头解析（真实标志 + 真实背景 + 真实矩形）。
test "real_mask_rect" {
  let real = concat([
    byte(0x02),
    byte(255),
    u32_bytes(1),
    u32_bytes(2),
    u32_bytes(3),
    u32_bytes(4),
  ])
  let mask = expect_mask(mask_bytes(10, 20, 30, 40, 0, 0, real))
  inspect(mask.real_flags() == Some(0x02), content="true")
  inspect(mask.real_default_color() == Some(255), content="true")
  // 真实标志没有 parameters_applied（bit 4），仍应使用 -2 用户蒙版。
  inspect(mask.uses_real_mask(), content="false")
  match mask.real_rect() {
    None => abort("expected a real mask rect")
    Some(rect) => {
      inspect(rect.top(), content="1")
      inspect(rect.left(), content="2")
      inspect(rect.bottom(), content="3")
      inspect(rect.right(), content="4")
    }
  }
  inspect(mask.trailing().length(), content="0")
}

///|
/// 真实标志的 bit 4 置位时才切换到 `-3` 真实蒙版。
test "real_mask_parameters_applied" {
  let real = concat([
    byte(0x10),
    byte(255),
    u32_bytes(1),
    u32_bytes(2),
    u32_bytes(3),
    u32_bytes(4),
  ])
  let mask = expect_mask(mask_bytes(0, 0, 1, 1, 0, 0, real))
  inspect(mask.uses_real_mask(), content="true")
}

///|
/// 没有真实蒙版头时永远不使用真实蒙版。
test "no_real_header_uses_user_mask" {
  let mask = expect_mask(mask_bytes(0, 0, 1, 1, 0, 0x10, byte(0)))
  inspect(is_none(mask.real_flags()), content="true")
  inspect(mask.uses_real_mask(), content="false")
}

///|
/// 标志位 bit 4 触发参数块：参数位是位掩码，字段长度不固定。
test "mask_parameters" {
  let extra = concat([byte(0x03), byte(64), b"\x00\x00\x00\x00\x00\x00\x00\x00"])
  let mask = expect_mask(mask_bytes(0, 0, 1, 1, 0, 0x10, extra))
  inspect(mask.has_parameters(), content="true")
  inspect(mask.parameters() == Some(3), content="true")
  inspect(mask.trailing().length(), content="0")
}

///|
/// 真实蒙版头与参数块可以同时存在。
test "real_mask_with_parameters" {
  let real = concat([
    byte(0),
    byte(0),
    u32_bytes(0),
    u32_bytes(0),
    u32_bytes(1),
    u32_bytes(1),
  ])
  let parameters = concat([byte(0x05), byte(100), byte(50)])
  let mask = expect_mask(
    mask_bytes(0, 0, 1, 1, 255, 0x10, concat([real, parameters])),
  )
  inspect(is_none(mask.real_rect()), content="false")
  inspect(mask.parameters() == Some(5), content="true")
  inspect(mask.trailing().length(), content="0")
}

///|
/// `LayerRecord::mask()` 用 `-3` 通道决定是否读真实蒙版头。
test "layer_record_mask_uses_real_channel" {
  let real = concat([
    byte(0),
    byte(0),
    u32_bytes(5),
    u32_bytes(6),
    u32_bytes(7),
    u32_bytes(8),
  ])
  let mask = mask_bytes(0, 0, 1, 1, 0, 0, real)
  let with_real = record_with(
    "WithReal",
    0,
    [(0, 0L), (-3, 0L)],
    mask,
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([with_real], 1, b"", false))
  match info.layers()[0].mask() {
    None => abort("expected a mask")
    Some(parsed) => inspect(is_none(parsed.real_rect()), content="false")
  }
  // 同样的字节，但没有 -3 通道：真实头不被识别，剩余字节原样保留。
  let without_real = record_with(
    "NoReal",
    0,
    [(0, 0L)],
    mask,
    b"",
    [],
    255,
    0,
    "norm",
    b"8BIM",
    false,
  )
  let info = parse_info(layer_info([without_real], 1, b"", false))
  match info.layers()[0].mask() {
    None => abort("expected a mask")
    Some(parsed) => {
      inspect(is_none(parsed.real_rect()), content="true")
      inspect(parsed.trailing().length(), content="18")
    }
  }
}

///|
/// 没有蒙版数据的图层返回 `None`。
test "mask_missing_returns_none" {
  let record = simple_record("Plain", 0, 1)
  let info = parse_info(layer_info([record], 1, b"", false))
  inspect(info.layers()[0].has_mask(), content="false")
  inspect(is_none(info.layers()[0].mask()), content="true")
}
