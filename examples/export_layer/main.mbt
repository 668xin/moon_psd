///|
/// 示例二：把指定图层导出成 PNG。
///
/// 运行（`tests/fixtures/` 不入库，需先 `python scripts/fetch_fixtures.py`）：
///   moon run examples/export_layer --target js -- tests/fixtures/2layers.psd 1 out.png
extern "js" fn read_file(path : String) -> Bytes =
  #|(path) => new Uint8Array(require("fs").readFileSync(String(path)))

///|
extern "js" fn write_file(path : String, data : Bytes) -> Unit =
  #|(path, data) => require("fs").writeFileSync(String(path), Buffer.from(data))

///|
fn main {
  let args = user_args()
  if args.length() < 3 {
    println(
      "用法：moon run examples/export_layer --target js -- <file.psd> <图层序号> <out.png>",
    )
    return
  }
  let index = match parse_int(args[1]) {
    None => {
      println("图层序号必须是整数")
      return
    }
    Some(v) => v
  }
  let data = read_file(args[0])
  let header = match @header.FileHeader::parse(data) {
    Err(e) => {
      println("头部解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  let layout = match @header.SectionLayout::parse(data) {
    Err(e) => {
      println("分区解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  let info = match
    @layer.LayerAndMask::parse(
      layout.layer_and_mask.slice(data),
      header.is_psb(),
      layout.layer_and_mask.offset,
    ) {
    Err(e) => {
      println("图层解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  let records = info.layer_info().layers()
  if index < 0 || index >= records.length() {
    println(
      "图层序号 \{index} 越界（共 \{records.length()} 条记录）",
    )
    return
  }
  let record = records[index]
  let pixels = match
    @composite.LayerPixels::decode(
      info.layer_info(),
      record,
      header.depth,
      header.is_psb(),
      16_777_216,
    ) {
    Err(e) => {
      println("解码失败  \{e}")
      return
    }
    Ok(None) => {
      println("\{record.display_name()} 没有可导出的像素")
      return
    }
    Ok(Some(v)) => v
  }
  let png = match
    @png.encode_rgba8(pixels.width(), pixels.height(), pixels.to_rgba8()) {
    Err(e) => {
      println("PNG 编码失败  \{e}")
      return
    }
    Ok(v) => v
  }
  write_file(args[2], png)
  println(
    "已导出  \{record.display_name()}  \{pixels.width()}×\{pixels.height()}  ->  \{args[2]}",
  )
}

///|
fn parse_int(text : String) -> Int32? {
  let chars = text.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut value = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
    i += 1
  }
  Some(value)
}

///|
fn user_args() -> Array[String] {
  let raw = @env.args()
  let out : Array[String] = []
  let mut leading = true
  for arg in raw {
    if leading {
      if arg == "node" ||
        arg.has_suffix("/node") ||
        arg.has_suffix("\\node") ||
        arg.has_suffix("node.exe") ||
        arg.has_suffix(".js") {
        continue
      }
      leading = false
    }
    out.push(arg)
  }
  out
}
