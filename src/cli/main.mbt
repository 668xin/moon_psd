///|
/// 命令行入口。
///
/// 库层只处理 `Bytes`、不做文件 IO，所有文件读写集中在这一层：
/// 通过 `extern "js"` 调宿主 Node 的 `fs`。这样库在三个后端都能编译，
/// 而本机唯一可靠的后端恰好就是 js。
///
/// 当前只实现 `info`——按计划它是 S1 的里程碑（能打印文件头与四分区）。
/// `build` / `check` / `extract` 随 S6–S8 补上。

///|
/// 读取整份文件。路径不存在或不可读时抛出，由 `main` 之外的调用点决定语义。
extern "js" fn read_file(path : String) -> Bytes =
  #|(path) => {
  #|  const fs = require("fs");
  #|  return new Uint8Array(fs.readFileSync(String(path)));
  #|}

///|
/// 程序入口。
fn main {
  let args = user_args()
  if args.length() == 0 {
    print_usage()
    return
  }
  let command = args[0]
  if command == "info" {
    if args.length() < 2 {
      println("error: info 需要一个文件路径")
      print_usage()
      return
    }
    cmd_info(args[1])
  } else if command == "help" || command == "--help" || command == "-h" {
    print_usage()
  } else {
    println("error: 未知命令 \{command}")
    print_usage()
  }
}

///|
/// `info`：打印文件头、四分区布局、色彩模式数据与图像资源摘要。
fn cmd_info(path : String) -> Unit {
  let data = read_file(path)
  println("moon_psd info")
  println("")
  println("文件      \{path}")
  println("大小      \{data.length()} 字节")
  let layout = match @header.SectionLayout::parse(data) {
    Err(e) => {
      println("解析失败  \{e}")
      return
    }
    Ok(l) => l
  }
  let header = match @header.FileHeader::parse(data) {
    Err(e) => {
      println("文件头解析失败  \{e}")
      return
    }
    Ok(h) => h
  }
  println(
    "格式      \{if header.is_psb() { "PSB (版本 2)" } else { "PSD (版本 1)" }}",
  )
  println("画布      \{header.width} × \{header.height}")
  println("通道      \{header.channels}")
  println("位深      \{header.depth}")
  println("色彩模式  \{header.color_mode}")
  println("像素数    \{header.pixel_count()}")
  println("")
  println("分区")
  print_span("Color Mode Data", layout.color_mode_data)
  print_span("Image Resources", layout.image_resources)
  print_span("Layer and Mask Info", layout.layer_and_mask)
  print_span("Image Data", layout.image_data)
  println("")
  // 色彩模式数据
  let cm = @color.ColorModeData::parse(layout.color_mode_data.slice(data))
  println("色彩模式数据  \{cm}")
  if cm.is_indexed_palette() {
    match cm.palette() {
      Some(palette) => println("  调色板前 8 色  \{palette_peek(palette)}")
      None => ()
    }
  }
  // 图像资源
  let section = layout.image_resources.slice(data)
  let resources = match
    @resource.ImageResources::parse_at(section, layout.image_resources.offset) {
    Err(e) => {
      println("图像资源解析失败  \{e}")
      return
    }
    Ok(r) => r
  }
  println("图像资源      \{resources.count()} 个块")
  for item in resources.items() {
    println(
      "  \{pad_left(item.id.to_string(), 5)}  \{pad_right("\{item.kind()}", 17)}  \{pad_right(if item.name == "" { "-" } else { item.name }, 12)}  \{item.summary()}",
    )
  }
  if !resources.is_fully_consumed() {
    println(
      "  警告：分区末尾有 \{resources.trailing().length()} 字节无法解析",
    )
  }
  // Image Data 的压缩方式（2 字节）
  if !layout.image_data.is_empty() {
    let body = layout.image_data.slice(data)
    if body.length() >= 2 {
      let compression = ((body[0].to_int() & 0xFF) << 8) |
        (body[1].to_int() & 0xFF)
      println("")
      println(
        "图像数据压缩  \{@spec.Compression::from_int(compression)} (值 \{compression})",
      )
    }
  }
}

///|
/// 打印一个分区的偏移与长度。
fn print_span(label : String, span : @header.Span) -> Unit {
  println(
    "  \{pad_right(label, 22)}偏移 \{pad_left(span.offset.to_string(), 9)}   长度 \{span.length}",
  )
}

///|
/// 取调色板前若干个颜色拼成一行，仅用于示例输出。
fn palette_peek(palette : Array[@color.RgbColor]) -> String {
  let sb = StringBuilder()
  let n = if palette.length() < 8 { palette.length() } else { 8 }
  for i in 0..<n {
    if i > 0 {
      sb.write_string(" ")
    }
    sb.write_string(palette[i].to_hex())
  }
  sb.to_string()
}

///|
/// 左对齐补空格到指定显示宽度。
fn pad_right(s : String, width : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string(s)
  let mut i = s.length()
  while i < width {
    sb.write_char(' ')
    i = i + 1
  }
  sb.to_string()
}

///|
/// 右对齐补空格到指定显示宽度。
fn pad_left(s : String, width : Int32) -> String {
  let sb = StringBuilder()
  let mut i = s.length()
  while i < width {
    sb.write_char(' ')
    i = i + 1
  }
  sb.write_string(s)
  sb.to_string()
}

///|
/// 去掉宿主运行时的路径参数，只留用户真正输入的参数。
///
/// js 后端下 `@env.args()` 是 `[node 可执行文件, 脚本路径, 用户参数...]`，
/// 与其它后端不同。这里按「看起来像运行时或脚本」逐个跳过，
/// 直到遇到第一个真实参数为止。
fn user_args() -> Array[String] {
  let raw = @env.args()
  let out : Array[String] = []
  let mut leading = true
  for i in 0..<raw.length() {
    let a = raw[i]
    if leading {
      let is_runtime = a == "node" ||
        a.has_suffix("/node") ||
        a.has_suffix("\\node") ||
        a.has_suffix("node.exe")
      if is_runtime || a.has_suffix(".js") {
        continue
      }
      leading = false
    }
    out.push(a)
  }
  out
}

///|
/// 用法说明。
fn print_usage() -> Unit {
  println("moon_psd — PSD / PSB 分层图像文档工具")
  println("")
  println("用法：moon_psd <命令> [参数]")
  println("")
  println("命令：")
  println(
    "  info <文件>    打印文件头、四分区布局、色彩模式数据与图像资源",
  )
  println("  help           显示本说明")
  println("")
  println("示例：")
  println("  moon run src/cli --target js -- info sample.psd")
}
