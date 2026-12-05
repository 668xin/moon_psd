///|
/// 命令行入口。
///
/// 库层只处理 `Bytes`、不做文件 IO，所有文件读写集中在这一层：
/// 通过 `extern "js"` 调宿主 Node 的 `fs`。所以库在三个后端都能编译，
/// 而这个可执行包本身只能在 js 后端构建（见 `moon.pkg` 的 `supported_targets`）。
///
/// 子命令：`info` / `layers` / `channels` / `check`（同义 `validate`）/ `diff` /
/// `dump` / `build` / `roundtrip` / `rewrite` / `bench`，全部支持 `--json`。

///|
/// 文件是否存在。缺失文件要在读之前判断，避免把宿主异常抛给用户。
extern "js" fn file_exists(path : String) -> Bool =
  #|(path) => require("fs").existsSync(String(path))

///|
/// 读取整份文件。
extern "js" fn read_file_raw(path : String) -> Bytes =
  #|(path) => new Uint8Array(require("fs").readFileSync(String(path)))

///|
/// 按 UTF-8 读取文本文件（描述文件用）。
extern "js" fn read_text_file_raw(path : String) -> String =
  #|(path) => require("fs").readFileSync(String(path), "utf8")

///|
/// 设置进程退出码，让脚本与 CI 能判断命令是否成功。
extern "js" fn set_exit_code(code : Int32) -> Unit =
  #|(code) => { process.exitCode = code }

///|
/// 打印一行错误并把退出码置为 1。所有「命令没能完成」的分支都走这里。
fn fail(message : String) -> Unit {
  println(message)
  set_exit_code(1)
}

///|
/// 读文件；不存在时打印一行错误并置退出码，调用方直接 `return`。
fn read_file(path : String) -> Bytes? {
  if !file_exists(path) {
    fail("error: 找不到文件 \{path}")
    return None
  }
  Some(read_file_raw(path))
}

///|
/// 读文本文件，语义同 `read_file`。
fn read_text_file(path : String) -> String? {
  if !file_exists(path) {
    fail("error: 找不到文件 \{path}")
    return None
  }
  Some(read_text_file_raw(path))
}

///|
/// 毫秒级时间戳，用于 `bench`。
extern "js" fn now_ms() -> Double =
  #|() => Date.now()

///|
/// 写出二进制文件，失败（目录不存在、无权限）时返回 false。
extern "js" fn write_file_raw(path : String, data : Bytes) -> Bool =
  #|(path, data) => {
  #|  try {
  #|    require("fs").writeFileSync(String(path), Buffer.from(data));
  #|    return true;
  #|  } catch (e) {
  #|    return false;
  #|  }
  #|}

///|
/// 写文件；失败时打印一行错误并置退出码。
fn write_file(path : String, data : Bytes) -> Bool {
  if write_file_raw(path, data) {
    return true
  }
  fail("error: 无法写入文件 \{path}")
  false
}

///|
/// 程序入口。
fn main {
  let args = user_args()
  if args.length() == 0 {
    print_usage()
    return
  }
  let command = args[0]
  let json = has_flag(args, "--json")
  if command == "info" {
    if args.length() < 2 {
      fail("error: info 需要一个文件路径")
      print_usage()
      return
    }
    cmd_info(args[1], json)
  } else if command == "layers" {
    if args.length() < 2 {
      fail("error: layers 需要一个文件路径")
      print_usage()
      return
    }
    let show_tags = has_flag(args, "--tags")
    cmd_layers(args[1], show_tags, json)
  } else if command == "channels" {
    if args.length() < 2 {
      fail("error: channels 需要一个文件路径")
      print_usage()
      return
    }
    cmd_channels(args[1], json)
  } else if command == "validate" || command == "check" {
    if args.length() < 2 {
      fail("error: check 需要一个文件路径")
      print_usage()
      return
    }
    cmd_validate(args[1], json)
  } else if command == "diff" {
    if args.length() < 3 {
      fail("error: diff 需要两个文件路径")
      print_usage()
      return
    }
    cmd_diff(args[1], args[2], json)
  } else if command == "dump" {
    if args.length() < 4 {
      fail("error: dump 需要 <文件> <图层序号> <输出.png>")
      print_usage()
      return
    }
    cmd_dump(args[1], args[2], args[3], json)
  } else if command == "build" {
    if args.length() < 3 {
      fail("error: build 需要 <描述文件> <输出.psd>")
      print_usage()
      return
    }
    cmd_build(args[1], args[2], json)
  } else if command == "roundtrip" {
    if args.length() < 2 {
      fail("error: roundtrip 需要一个文件路径")
      print_usage()
      return
    }
    cmd_roundtrip(args[1], json)
  } else if command == "rewrite" {
    if args.length() < 3 {
      fail("error: rewrite 需要 <输入> <输出>")
      print_usage()
      return
    }
    cmd_rewrite(args[1], args[2], json)
  } else if command == "bench" {
    if args.length() < 2 {
      fail("error: bench 需要一个文件路径")
      print_usage()
      return
    }
    let iterations = if args.length() >= 3 {
      match parse_int_text(args[2]) {
        Some(v) => v
        None => 5
      }
    } else {
      5
    }
    cmd_bench(args[1], iterations, json)
  } else if command == "help" || command == "--help" || command == "-h" {
    print_usage()
  } else {
    fail("error: 未知命令 \{command}")
    print_usage()
  }
}

///|
/// 参数里是否有某个开关。
fn has_flag(args : Array[String], flag : String) -> Bool {
  for arg in args {
    if arg == flag {
      return true
    }
  }
  false
}

///|
/// `info`：打印文件头、四分区布局、色彩模式数据与图像资源摘要。
fn cmd_info(path : String, json : Bool) -> Unit {
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  if json {
    print_info_json(path, data)
    return
  }
  println("moon_psd info")
  println("")
  println("文件      \{path}")
  println("大小      \{data.length()} 字节")
  let (header, layout) = match load_header_layout(path, data, false) {
    Some(v) => v
    None => return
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
      fail("图像资源解析失败  \{e}")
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
fn cmd_layers(path : String, show_tags : Bool, json : Bool) -> Unit {
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  if json {
    print_layers_json(path, data, show_tags)
    return
  }
  println("moon_psd layers")
  println("")
  println("文件      \{path}")
  let doc = match load_document(path, data, false) {
    Some(v) => v
    None => return
  }
  let header = doc.header
  println("格式      \{if header.is_psb() { "PSB" } else { "PSD" }}")
  println("画布      \{header.width} × \{header.height}")
  println("")
  let info = doc.layer_and_mask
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
fn cmd_channels(path : String, json : Bool) -> Unit {
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  if json {
    print_channels_json(path, data)
    return
  }
  println("moon_psd channels")
  println("")
  println("文件      \{path}")
  let doc = match load_document(path, data, false) {
    Some(v) => v
    None => return
  }
  let header = doc.header
  let info = doc.layer_and_mask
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
          Some(mask) =>
            if id == @spec.channel_id_real_mask {
              match mask.real_rect() {
                Some(real) => {
                  width = real.width()
                  height = real.height()
                }
                None => {
                  width = mask.rect().width()
                  height = mask.rect().height()
                }
              }
            } else {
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
  let (minimum, maximum, mean) = sample_stats(data)
  "min \{fmt3(minimum)}  max \{fmt3(maximum)}  mean \{fmt3(mean)}"
}

///|
/// 样本的最小、最大与均值。32 位浮点通道可能超出 [0, 1]，按原值统计。
fn sample_stats(data : @channel.ChannelData) -> (Double, Double, Double) {
  if data.sample_count() == 0 {
    return (0.0, 0.0, 0.0)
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
  (minimum, maximum, sum / data.sample_count().to_double())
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
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  let report = @validate.validate(data)
  if json {
    println(report.to_json())
  } else {
    println("moon_psd validate")
    println("")
    println("文件      \{path}")
    println(report.to_text())
  }
  // 有结构性错误时退出码置 1，让 CI 能直接用 check 当门禁；警告与提示不影响退出码。
  if report.error_count() > 0 {
    set_exit_code(1)
  }
}

///|
/// `diff`：两份文件的结构差分，输出 Markdown。
fn cmd_diff(left_path : String, right_path : String, json : Bool) -> Unit {
  let left = match read_file(left_path) {
    None => return
    Some(value) => value
  }
  let right = match read_file(right_path) {
    None => return
    Some(value) => value
  }
  // 差分只对能正常解析的文件有意义；解析失败按命令失败处理，避免输出「0 项差异」。
  match load_header_layout(left_path, left, json) {
    None => return
    Some(_) => ()
  }
  match load_header_layout(right_path, right, json) {
    None => return
    Some(_) => ()
  }
  let diffs = @validate.diff_documents(left, right)
  if json {
    let out = StringBuilder()
    out.write_string("{\"left\":\"\{json_escape(left_path)}\",")
    out.write_string("\"right\":\"\{json_escape(right_path)}\",")
    out.write_string("\"count\":\{diffs.length()},\"differences\":[")
    for i in 0..<diffs.length() {
      if i > 0 {
        out.write_string(",")
      }
      let diff = diffs[i]
      out.write_string("{\"field\":\"\{json_escape(diff.field)}\",")
      out.write_string("\"left\":\"\{json_escape(diff.left)}\",")
      out.write_string("\"right\":\"\{json_escape(diff.right)}\"}")
    }
    out.write_string("]}")
    println(out.to_string())
  } else {
    println(@validate.diff_markdown(left_path, right_path, diffs))
  }
}

///|
/// `info --json`：头部、分区、资源清单的机器可读版本。
fn print_info_json(path : String, data : Bytes) -> Unit {
  let (header, layout) = match load_header_layout(path, data, true) {
    Some(v) => v
    None => return
  }
  let out = StringBuilder()
  out.write_string("{\"file\":\"\{json_escape(path)}\",")
  out.write_string("\"size\":\{data.length()},")
  out.write_string(
    "\"format\":\"\{if header.is_psb() { "PSB" } else { "PSD" }}\",",
  )
  out.write_string("\"width\":\{header.width},\"height\":\{header.height},")
  out.write_string("\"channels\":\{header.channels},")
  out.write_string("\"depth\":\"\{header.depth}\",")
  out.write_string("\"color_mode\":\"\{header.color_mode}\",")
  out.write_string("\"sections\":{")
  out.write_string("\"color_mode_data\":\{span_json(layout.color_mode_data)},")
  out.write_string("\"image_resources\":\{span_json(layout.image_resources)},")
  out.write_string("\"layer_and_mask\":\{span_json(layout.layer_and_mask)},")
  out.write_string("\"image_data\":\{span_json(layout.image_data)}},")
  out.write_string("\"resources\":[")
  match
    @resource.ImageResources::parse_at(
      layout.image_resources.slice(data),
      layout.image_resources.offset,
    ) {
    Err(e) =>
      out.write_string("],\"resource_error\":\"\{json_escape("\{e}")}\"}")
    Ok(resources) => {
      for i in 0..<resources.items().length() {
        if i > 0 {
          out.write_string(",")
        }
        let item = resources.items()[i]
        out.write_string("{\"id\":\{item.id},")
        out.write_string("\"name\":\"\{json_escape(item.name)}\",")
        out.write_string("\"kind\":\"\{item.kind()}\",")
        out.write_string("\"bytes\":\{item.data.length()},")
        out.write_string("\"summary\":\"\{json_escape(item.summary())}\"}")
      }
      out.write_string("]}")
    }
  }
  println(out.to_string())
}

///|
/// 记录是否为组标记。`lsct` 的 0 表示普通图层，1/2 为组头，3 为组边界。
fn is_group_record(record : @layer.LayerRecord) -> Bool {
  match record.section_divider() {
    Some(1) | Some(2) | Some(3) => true
    _ => false
  }
}

///|
/// `layers --json`：图层记录清单。
fn print_layers_json(path : String, data : Bytes, show_tags : Bool) -> Unit {
  let doc = match load_document(path, data, true) {
    Some(v) => v
    None => return
  }
  let header = doc.header
  let lam = doc.layer_and_mask
  let info = lam.layer_info()
  let tree = @layer.LayerTree::build(info.layers())
  let out = StringBuilder()
  out.write_string("{\"file\":\"\{json_escape(path)}\",")
  out.write_string(
    "\"format\":\"\{if header.is_psb() { "PSB" } else { "PSD" }}\",",
  )
  out.write_string("\"width\":\{header.width},\"height\":\{header.height},")
  out.write_string("\"records\":\{info.layers().length()},")
  out.write_string("\"layers\":\{tree.leaf_count()},")
  out.write_string(
    "\"degraded\":\{if tree.is_degraded() { "true" } else { "false" }},",
  )
  out.write_string("\"items\":[")
  for i in 0..<info.layers().length() {
    if i > 0 {
      out.write_string(",")
    }
    let record = info.layers()[i]
    let rect = record.rect()
    out.write_string("{\"index\":\{i},")
    out.write_string("\"name\":\"\{json_escape(record.display_name())}\",")
    out.write_string(
      "\"group\":\{if is_group_record(record) { "true" } else { "false" }},",
    )
    out.write_string("\"divider\":")
    match record.section_divider() {
      Some(value) => out.write_string("\{value}")
      None => out.write_string("null")
    }
    out.write_string(",")
    out.write_string(
      "\"visible\":\{if record.is_visible() { "true" } else { "false" }},",
    )
    out.write_string(
      "\"clipping\":\{if record.is_clipping() { "true" } else { "false" }},",
    )
    out.write_string("\"blend\":\"\{json_escape(record.blend_key())}\",")
    out.write_string("\"opacity\":\{record.opacity()},")
    out.write_string(
      "\"rect\":{\"top\":\{rect.top()},\"left\":\{rect.left()},\"bottom\":\{rect.bottom()},\"right\":\{rect.right()}},",
    )
    out.write_string("\"channels\":\{record.channel_count()}")
    if show_tags {
      out.write_string(",\"tags\":[")
      for j in 0..<record.tagged_blocks().length() {
        if j > 0 {
          out.write_string(",")
        }
        let tag = record.tagged_blocks()[j]
        out.write_string("{\"key\":\"\{json_escape(tag.key())}\",")
        out.write_string("\"kind\":\"\{tag.kind()}\",")
        out.write_string("\"bytes\":\{tag.data().length()}}")
      }
      out.write_string("]")
    }
    out.write_string("}")
  }
  out.write_string("]}")
  println(out.to_string())
}

///|
/// `channels --json`：逐层逐通道的解码统计。
fn print_channels_json(path : String, data : Bytes) -> Unit {
  let doc = match load_document(path, data, true) {
    Some(v) => v
    None => return
  }
  let header = doc.header
  let lam = doc.layer_and_mask
  let out = StringBuilder()
  out.write_string("{\"file\":\"\{json_escape(path)}\",")
  out.write_string(
    "\"format\":\"\{if header.is_psb() { "PSB" } else { "PSD" }}\",",
  )
  out.write_string("\"depth\":\"\{header.depth}\",")
  out.write_string("\"layers\":[")
  let info = lam.layer_info()
  let mut first_layer = true
  for record in info.layers() {
    if record.channel_count() == 0 {
      continue
    }
    if !first_layer {
      out.write_string(",")
    }
    first_layer = false
    out.write_string("{\"name\":\"\{json_escape(record.display_name())}\",")
    out.write_string("\"channels\":[")
    let mut first_channel = true
    for channel in record.channels() {
      let id = channel.id()
      let is_mask = id == @spec.channel_id_user_mask ||
        id == @spec.channel_id_real_mask
      let mut width = record.rect().width()
      let mut height = record.rect().height()
      if is_mask {
        match record.mask() {
          Some(mask) =>
            if id == @spec.channel_id_real_mask {
              match mask.real_rect() {
                Some(real) => {
                  width = real.width()
                  height = real.height()
                }
                None => {
                  width = mask.rect().width()
                  height = mask.rect().height()
                }
              }
            } else {
              width = mask.rect().width()
              height = mask.rect().height()
            }
          None => ()
        }
      }
      let raw = match info.channel_data(channel) {
        None => None
        Some(v) => Some(v)
      }
      let decoded = match raw {
        None => None
        Some(bytes) =>
          match
            @channel.ChannelData::decode(
              bytes,
              width,
              height,
              header.depth,
              header.is_psb(),
            ) {
            Ok(v) => Some(v)
            Err(_) => None
          }
      }
      if !first_channel {
        out.write_string(",")
      }
      first_channel = false
      out.write_string("{\"id\":\{id},")
      out.write_string("\"label\":\"\{json_escape(channel.label())}\",")
      out.write_string("\"mask\":\{if is_mask { "true" } else { "false" }},")
      out.write_string("\"width\":\{width},\"height\":\{height},")
      match decoded {
        None => out.write_string("\"ok\":false}")
        Some(value) => {
          let (minimum, maximum, mean) = sample_stats(value)
          out.write_string("\"ok\":true,")
          out.write_string("\"compression\":\"\{value.compression()}\",")
          out.write_string("\"bytes\":\{value.bytes().length()},")
          out.write_string("\"min\":\{fmt3(minimum)},")
          out.write_string("\"max\":\{fmt3(maximum)},")
          out.write_string("\"mean\":\{fmt3(mean)}}")
        }
      }
    }
    out.write_string("]}")
  }
  out.write_string("]}")
  println(out.to_string())
}

///|
/// 一个 span 的 JSON 对象。
fn span_json(span : @header.Span) -> String {
  "{\"offset\":\{span.offset},\"length\":\{span.length}}"
}

///|
/// `dump`：把指定序号的图层解码成 PNG。
fn cmd_dump(
  path : String,
  index_text : String,
  out_path : String,
  json : Bool,
) -> Unit {
  let index = match parse_int_text(index_text) {
    None => {
      fail("error: 图层序号必须是整数")
      return
    }
    Some(v) => v
  }
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  let doc = match load_document(path, data, false) {
    Some(v) => v
    None => return
  }
  let header = doc.header
  let lam = doc.layer_and_mask
  let records = lam.layer_info().layers()
  if index < 0 || index >= records.length() {
    fail(
      "error: 图层序号 \{index} 越界（共 \{records.length()} 条记录）",
    )
    return
  }
  let record = records[index]
  let pixels = match
    @composite.LayerPixels::decode(
      lam.layer_info(),
      record,
      header.depth,
      header.is_psb(),
      16_777_216,
    ) {
    Err(e) => {
      fail("图层像素解码失败  \{e}")
      return
    }
    Ok(None) => {
      fail(
        "error: 图层 \{record.display_name()} 没有可导出的像素（组标记或文字/调整层）",
      )
      return
    }
    Ok(Some(v)) => v
  }
  let rgba = pixels.to_rgba8()
  let png = match @png.encode_rgba8(pixels.width(), pixels.height(), rgba) {
    Err(e) => {
      fail("PNG 编码失败  \{e}")
      return
    }
    Ok(v) => v
  }
  if !write_file(out_path, png) {
    return
  }
  if json {
    println(
      "{\"file\":\"\{json_escape(path)}\",\"layer\":\{index},\"name\":\"\{json_escape(record.display_name())}\",\"width\":\{pixels.width()},\"height\":\{pixels.height()},\"png_bytes\":\{png.length()},\"output\":\"\{json_escape(out_path)}\"}",
    )
  } else {
    println(
      "已导出  \{record.display_name()}  \{pixels.width()}×\{pixels.height()}  \{png.length()} 字节  ->  \{out_path}",
    )
  }
}

///|
/// `build`：把描述文件编译成 PSD / PSB。
fn cmd_build(spec_path : String, out_path : String, json : Bool) -> Unit {
  let text = match read_text_file(spec_path) {
    None => return
    Some(value) => value
  }
  let spec = match @build.parse_spec(text) {
    Err(e) => {
      fail("描述文件解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  let bytes = match @build.build_document(spec) {
    Err(e) => {
      fail("生成失败  \{e}")
      return
    }
    Ok(v) => v
  }
  if !write_file(out_path, bytes) {
    return
  }
  if json {
    println(
      "{\"ok\":true,\"output\":\"\{json_escape(out_path)}\",\"bytes\":\{bytes.length()},\"width\":\{spec.width()},\"height\":\{spec.height()},\"psb\":\{if spec.is_psb() { "true" } else { "false" }},\"items\":\{spec.items().length()}}",
    )
  } else {
    println(
      "已生成  \{out_path}  \{bytes.length()} 字节  画布 \{spec.width()}×\{spec.height()}  \{spec.items().length()} 条图层指令",
    )
  }
}

///|
/// `roundtrip`：`parse → write → parse` 的结构与像素一致性。
fn cmd_roundtrip(path : String, json : Bool) -> Unit {
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  match @roundtrip.verify(data) {
    Err(e) => fail("往返校验失败  \{e}")
    Ok(report) =>
      if json {
        println(report.to_json())
      } else {
        println("moon_psd roundtrip")
        println("")
        println("文件      \{path}")
        println(report.to_text())
      }
  }
}

///|
/// 解析十进制整数参数。
fn parse_int_text(text : String) -> Int32? {
  let chars = text.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1
  if chars[0] == '-' {
    sign = -1
    i = 1
  }
  let mut value = 0
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
    i += 1
  }
  Some(sign * value)
}

///|
/// JSON 字符串转义。
fn json_escape(value : String) -> String {
  let out = StringBuilder()
  for c in value {
    if c == '"' {
      out.write_string("\\\"")
    } else if c == '\\' {
      out.write_string("\\\\")
    } else if c == '\n' {
      out.write_string("\\n")
    } else if c == '\r' {
      out.write_string("\\r")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// 已解析的文档骨架。
struct DocumentParts {
  header : @header.FileHeader
  layer_and_mask : @layer.LayerAndMask
}

///|
/// 输出带文件名的 JSON 错误对象。
fn json_error(path : String, message : String) -> Unit {
  println(
    "{\"file\":\"\{json_escape(path)}\",\"error\":\"\{json_escape(message)}\"}",
  )
  set_exit_code(1)
}

///|
/// 解析文件头与四分区布局；失败时按文本或 JSON 输出并返回 `None`。
fn load_header_layout(
  path : String,
  data : Bytes,
  json : Bool,
) -> (@header.FileHeader, @header.SectionLayout)? {
  let header = match @header.FileHeader::parse(data) {
    Err(e) => {
      if json {
        json_error(path, "\{e}")
      } else {
        fail("文件头解析失败  \{e}")
      }
      return None
    }
    Ok(v) => v
  }
  let layout = match @header.SectionLayout::parse(data) {
    Err(e) => {
      if json {
        json_error(path, "\{e}")
      } else {
        fail("解析失败  \{e}")
      }
      return None
    }
    Ok(v) => v
  }
  Some((header, layout))
}

///|
/// 解析文件头、四分区与 Layer and Mask；失败时按文本或 JSON 输出并返回 `None`。
fn load_document(path : String, data : Bytes, json : Bool) -> DocumentParts? {
  let (header, layout) = match load_header_layout(path, data, json) {
    Some(v) => v
    None => return None
  }
  let layer_and_mask = match
    @layer.LayerAndMask::parse(
      layout.layer_and_mask.slice(data),
      header.is_psb(),
      layout.layer_and_mask.offset,
    ) {
    Err(e) => {
      if json {
        json_error(path, "\{e}")
      } else {
        fail("图层解析失败  \{e}")
      }
      return None
    }
    Ok(v) => v
  }
  Some({ header, layer_and_mask, })
}

///|
/// `rewrite`：解析后按规范重新序列化，写出一份新文件。
fn cmd_rewrite(path : String, out_path : String, json : Bool) -> Unit {
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  match @roundtrip.rewrite(data) {
    Err(e) => fail("重写失败  \{e}")
    Ok(bytes) => {
      if !write_file(out_path, bytes) {
        return
      }
      if json {
        println(
          "{\"ok\":true,\"input\":\"\{json_escape(path)}\",\"output\":\"\{json_escape(out_path)}\",\"input_bytes\":\{data.length()},\"output_bytes\":\{bytes.length()}}",
        )
      } else {
        println(
          "已重写  \{path}  ->  \{out_path}  \{data.length()} → \{bytes.length()} 字节",
        )
      }
    }
  }
}

///|
/// `bench`：在进程内重复解析与重写图层分区，报告平均耗时。
fn cmd_bench(path : String, iterations_arg : Int32, json : Bool) -> Unit {
  let iterations = if iterations_arg < 1 {
    1
  } else if iterations_arg > 100 {
    100
  } else {
    iterations_arg
  }
  let data = match read_file(path) {
    None => return
    Some(value) => value
  }
  let first = match bench_parse(data) {
    Err(e) => {
      fail("解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  let (resource_count, layer_count) = first
  let start = now_ms()
  for _ in 0..<iterations {
    let _ = bench_parse(data)
  }
  let parse_ms = (now_ms() - start) / iterations.to_double()
  let header = @header.FileHeader::parse(data).unwrap()
  let layout = @header.SectionLayout::parse(data).unwrap()
  let mut write_ms = 0.0
  if layout.layer_and_mask.length > 0 {
    let lam = @layer.LayerAndMask::parse(
      layout.layer_and_mask.slice(data),
      header.is_psb(),
      layout.layer_and_mask.offset,
    ).unwrap()
    let start_write = now_ms()
    for _ in 0..<iterations {
      let _ = @writer.write_layer_and_mask(lam, header.is_psb())
    }
    write_ms = (now_ms() - start_write) / iterations.to_double()
  }
  if json {
    println(
      "{\"file\":\"\{json_escape(path)}\",\"bytes\":\{data.length()},\"iterations\":\{iterations},\"parse_ms\":\{fmt3(parse_ms)},\"write_ms\":\{fmt3(write_ms)},\"resources\":\{resource_count},\"layers\":\{layer_count}}",
    )
  } else {
    println("moon_psd bench")
    println("")
    println("文件      \{path}  \{data.length()} 字节")
    println("迭代      \{iterations} 次")
    println(
      "解析      \{fmt3(parse_ms)} ms/次  （资源 \{resource_count} 块，图层 \{layer_count} 条）",
    )
    println("重写      \{fmt3(write_ms)} ms/次  （Layer and Mask 分区）")
  }
}

///|
/// 完整跑一遍解析链路，返回资源块数与图层记录数。
fn bench_parse(data : Bytes) -> Result[(Int32, Int32), @error.PsdError] {
  let header = match @header.FileHeader::parse(data) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let layout = match @header.SectionLayout::parse(data) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let resources = match
    @resource.ImageResources::parse_at(
      layout.image_resources.slice(data),
      layout.image_resources.offset,
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let lam = match
    @layer.LayerAndMask::parse(
      layout.layer_and_mask.slice(data),
      header.is_psb(),
      layout.layer_and_mask.offset,
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  Ok((resources.items().length(), lam.layer_count()))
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
  println("  check <文件>   结构校验，按 error/warning/info 分级")
  println("    （validate 为同义命令）")
  println("    --json       输出 JSON 报告")
  println(
    "  dump <文件> <图层序号> <输出.png>  导出图层像素为 PNG",
  )
  println(
    "  build <描述文件> <输出.psd>       从描述文件生成 PSD/PSB",
  )
  println(
    "  roundtrip <文件>  parse→write→parse 结构与像素一致性",
  )
  println("  rewrite <输入> <输出>  解析后按规范重新序列化")
  println("  bench <文件> [迭代次数]  进程内解析与重写耗时")
  println("  diff <左> <右> 两份文件的结构差分（Markdown）")
  println("  help           显示本说明")
  println("")
  println("所有命令都支持 --json 机器可读输出。")
  println(
    "退出码：0 表示成功；1 表示命令失败（含 check 发现结构性错误）。",
  )
  println("")
  println("示例：")
  println("  moon run src/cli --target js -- info sample.psd")
  println("  moon run src/cli --target js -- layers sample.psd --tags")
  println("  moon run src/cli --target js -- check sample.psd --json")
  println("  moon run src/cli --target js -- dump sample.psd 0 out.png")
  println("  moon run src/cli --target js -- build spec.txt out.psd")
  println("  moon run src/cli --target js -- roundtrip sample.psd")
}
