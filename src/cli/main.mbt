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
  } else if command == "layers" {
    if args.length() < 2 {
      println("error: layers 需要一个文件路径")
      print_usage()
      return
    }
    let show_tags = args.length() >= 3 && args[2] == "--tags"
    cmd_layers(args[1], show_tags)
  } else if command == "channels" {
    if args.length() < 2 {
      println("error: channels 需要一个文件路径")
      print_usage()
      return
    }
    cmd_channels(args[1])
  } else if command == "validate" {
    if args.length() < 2 {
      println("error: validate 需要一个文件路径")
      print_usage()
      return
    }
    let json = args.length() >= 3 && args[2] == "--json"
    cmd_validate(args[1], json)
  } else if command == "diff" {
    if args.length() < 3 {
      println("error: diff 需要两个文件路径")
      print_usage()
      return
    }
    cmd_diff(args[1], args[2])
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
/// `layers`：打印图层树与每层摘要。`show_tags` 为真时逐层展开附加信息块。
fn cmd_layers(path : String, show_tags : Bool) -> Unit {
  let data = read_file(path)
  println("moon_psd layers")
  println("")
  println("文件      \{path}")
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
  println("格式      \{if header.is_psb() { "PSB" } else { "PSD" }}")
  println("画布      \{header.width} × \{header.height}")
  println("")
  let section = layout.layer_and_mask.slice(data)
  let info = match
    @layer.LayerAndMask::parse(
      section,
      header.is_psb(),
      layout.layer_and_mask.offset,
    ) {
    Err(e) => {
      println("图层解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  println("图层记录    \{info.layer_count()} 条（含组标记）")
  println(
    "图层来源    \{if info.is_from_layer_tag() { "Lr16/Lr32 附加信息块" } else { "Layer Info 分区" }}",
  )
  println("全局蒙版    \{info.global_mask()}")
  println("附加信息块  \{info.additional_blocks().count()} 个")
  println("")
  if info.layer_info().has_transparency_merged() {
    println(
      "注意        图层计数为负：首通道携带合并结果的透明信息",
    )
    println("")
  }
  let tree = @layer.LayerTree::build(info.layer_info().layers())
  for record in info.layer_info().layers() {
    if record.extra_trailing().length() > 0 {
      println(
        "警告      图层 \{record.display_name()} 的附加信息块末尾有 \{record.extra_trailing().length()} 字节未解析",
      )
    }
  }
  if info.additional_blocks().trailing().length() > 0 {
    println(
      "警告      分区附加信息块末尾有 \{info.additional_blocks().trailing().length()} 字节未解析",
    )
  }
  if tree.is_degraded() {
    for diagnostic in tree.diagnostics() {
      println("警告      \{diagnostic}")
    }
    println("")
  }
  println("实际图层    \{tree.leaf_count()} 个")
  if tree.root_count() == 0 {
    println("（无图层）")
  } else {
    println("")
    println("图层树（自下而上）")
    print_layer_nodes(tree.roots(), 0, show_tags)
  }
}

///|
/// `channels`：解码每层的颜色、透明与蒙版通道，打印压缩方式与样本统计。
///
/// 蒙版通道（-2 / -3）的尺寸取**蒙版矩形**，与图层矩形通常不同；
/// 空蒙版只有 2 字节压缩方式，没有像素可解码。
fn cmd_channels(path : String) -> Unit {
  let data = read_file(path)
  println("moon_psd channels")
  println("")
  println("文件      \{path}")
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
  let section = layout.layer_and_mask.slice(data)
  let info = match
    @layer.LayerAndMask::parse(
      section,
      header.is_psb(),
      layout.layer_and_mask.offset,
    ) {
    Err(e) => {
      println("图层解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  println("格式      \{if header.is_psb() { "PSB" } else { "PSD" }}")
  println("画布      \{header.width} × \{header.height}")
  println("位深      \{header.depth}")
  println("")
  let layer_info = info.layer_info()
  let mut printed = false
  for record in layer_info.layers() {
    if record.channel_count() == 0 {
      continue
    }
    printed = true
    println("\{record.display_name()}  \{record.rect().describe()}")
    for channel in record.channels() {
      let id = channel.id()
      let is_mask = id == @spec.channel_id_user_mask ||
        id == @spec.channel_id_real_mask
      let mut width = record.rect().width()
      let mut height = record.rect().height()
      let mut label = channel.label()
      if is_mask {
        label = label + "(蒙版)"
        match record.mask() {
          Some(mask) => {
            width = mask.rect().width()
            height = mask.rect().height()
          }
          None => ()
        }
        if width <= 0 || height <= 0 {
          println("  \{pad_right(label, 17)}  空蒙版（无像素）")
          continue
        }
      }
      let raw = match layer_info.channel_data(channel) {
        None => {
          println("  \{pad_right(label, 17)}  通道数据定位失败")
          continue
        }
        Some(b) => b
      }
      let decoded = match
        @channel.ChannelData::decode(
          raw,
          width,
          height,
          header.depth,
          header.is_psb(),
        ) {
        Err(e) => {
          println("  \{pad_right(label, 17)}  解码失败  \{e}")
          continue
        }
        Ok(v) => v
      }
      println(
        "  \{pad_right(label, 17)}  \{pad_right("\{decoded.compression()}", 13)}  \{pad_right("\{width}×\{height}", 11)}  \{pad_left(decoded.bytes().length().to_string(), 8)} 字节  \{sample_summary(decoded)}",
      )
    }
    println("")
  }
  if !printed {
    println("（没有可解码的图层通道）")
  }
}

///|
/// 样本范围与均值。32 位浮点通道可能超出 [0, 1]，按原值统计。
fn sample_summary(data : @channel.ChannelData) -> String {
  if data.sample_count() == 0 {
    return "（无样本）"
  }
  let mut minimum = 0.0
  let mut maximum = 0.0
  let mut sum = 0.0
  let mut first = true
  for r in 0..<data.height() {
    for c in 0..<data.width() {
      match data.sample_at(r, c) {
        None => ()
        Some(value) => {
          if first {
            minimum = value
            maximum = value
            first = false
          } else {
            if value < minimum {
              minimum = value
            }
            if value > maximum {
              maximum = value
            }
          }
          sum = sum + value
        }
      }
    }
  }
  "min \{fmt3(minimum)}  max \{fmt3(maximum)}  mean \{fmt3(sum / data.sample_count().to_double())}"
}

///|
/// 保留 3 位小数的定点输出。
///
/// 32 位浮点通道可能是极大的 HDR 值，先夹到 ±10^6 再换算，避免 `to_int` 溢出。
fn fmt3(value : Double) -> String {
  let clamped = if value < -1000000.0 {
    -1000000.0
  } else if value > 1000000.0 {
    1000000.0
  } else {
    value
  }
  let scaled = if clamped >= 0.0 {
    (clamped * 1000.0 + 0.5).to_int()
  } else {
    (clamped * 1000.0 - 0.5).to_int()
  }
  let sign = if scaled < 0 { "-" } else { "" }
  let magnitude = if scaled < 0 { -scaled } else { scaled }
  let whole = magnitude / 1000
  let fraction = magnitude % 1000
  let pad = if fraction < 10 { "00" } else if fraction < 100 { "0" } else { "" }
  "\{sign}\{whole}.\{pad}\{fraction}"
}

///|
/// 递归打印图层树。
fn print_layer_nodes(
  nodes : Array[@layer.LayerNode],
  depth : Int32,
  show_tags : Bool,
) -> Unit {
  for node in nodes {
    let record = node.record()
    let indent = indent_of(depth)
    if node.is_group() {
      println(
        "\{indent}[组] \{record.display_name()}  \{visibility(record)}  混合 [\{record.blend_key()}]  \{record.opacity()}/255  \{record.channel_count()} 通道  \{node.child_count()} 子项",
      )
    } else {
      println(
        "\{indent}- \{record.display_name()}  \{record.rect().describe()}  \{visibility(record)}  混合 [\{record.blend_key()}]  \{record.opacity()}/255  \{record.channel_count()} 通道\{mask_note(record)}\{clipping_note(record)}",
      )
    }
    if show_tags {
      print_tagged_blocks(record.tagged_blocks(), depth + 1)
    }
    if node.child_count() > 0 {
      print_layer_nodes(node.children(), depth + 1, show_tags)
    }
  }
}

///|
/// 可见性文案。
fn visibility(record : @layer.LayerRecord) -> String {
  if record.is_visible() {
    "可见"
  } else {
    "隐藏"
  }
}

///|
/// 蒙版状态文案。没有蒙版时为空串。
fn mask_note(record : @layer.LayerRecord) -> String {
  if !record.has_mask() {
    return ""
  }
  match record.mask() {
    None => "  蒙版(原始)"
    Some(mask) =>
      if mask.is_disabled() {
        "  蒙版(停用)"
      } else if mask.is_inverted() {
        "  蒙版(反相)"
      } else {
        "  蒙版"
      }
  }
}

///|
/// 剪贴标记文案。
fn clipping_note(record : @layer.LayerRecord) -> String {
  if record.is_clipping() {
    "  [剪贴]"
  } else {
    ""
  }
}

///|
/// 打印一层上的附加信息块。
fn print_tagged_blocks(
  blocks : Array[@layer.TaggedBlock],
  depth : Int32,
) -> Unit {
  for block in blocks {
    println("\{indent_of(depth)}· \{block.describe()}  ·  \{block.kind()}")
  }
}

///|
/// 每层缩进两个空格。
fn indent_of(depth : Int32) -> String {
  let sb = StringBuilder()
  let mut i = 0
  while i < depth {
    sb.write_string("  ")
    i = i + 1
  }
  sb.to_string()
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
/// `validate`：分级打印结构问题，`--json` 输出机器可读报告。
fn cmd_validate(path : String, json : Bool) -> Unit {
  let data = read_file(path)
  let report = @validate.validate(data)
  if json {
    println(report.to_json())
    return
  }
  println("moon_psd validate")
  println("")
  println("文件      \{path}")
  println(report.to_text())
}

///|
/// `diff`：两份文件的结构差分，输出 Markdown。
fn cmd_diff(left_path : String, right_path : String) -> Unit {
  let left = read_file(left_path)
  let right = read_file(right_path)
  let diffs = @validate.diff_documents(left, right)
  println(@validate.diff_markdown(left_path, right_path, diffs))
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
  println("  layers <文件>  打印图层树与每层摘要")
  println("    --tags       额外展开每层的附加信息块")
  println(
    "  channels <文件> 解码图层通道并打印压缩方式与样本统计",
  )
  println("  validate <文件> 结构校验，按 error/warning/info 分级")
  println("    --json       输出 JSON 报告")
  println("  diff <左> <右> 两份文件的结构差分（Markdown）")
  println("  help           显示本说明")
  println("")
  println("示例：")
  println("  moon run src/cli --target js -- info sample.psd")
  println("  moon run src/cli --target js -- layers sample.psd")
  println("  moon run src/cli --target js -- layers sample.psd --tags")
  println("  moon run src/cli --target js -- channels sample.psd")
}
