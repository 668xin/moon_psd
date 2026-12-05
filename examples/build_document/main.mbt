///|
/// 示例三：从描述文件生成多层 PSD。
///
/// 运行（描述文件在仓库内，无需外部样本）：
///   moon run examples/build_document --target js -- examples/specs/demo.txt out.psd
extern "js" fn read_text(path : String) -> String =
  #|(path) => require("fs").readFileSync(String(path), "utf8")

///|
extern "js" fn write_file(path : String, data : Bytes) -> Unit =
  #|(path, data) => require("fs").writeFileSync(String(path), Buffer.from(data))

///|
fn main {
  let args = user_args()
  if args.length() < 2 {
    println(
      "用法：moon run examples/build_document --target js -- <描述文件> <out.psd>",
    )
    return
  }
  let text = read_text(args[0])
  let spec = match @build.parse_spec(text) {
    Err(e) => {
      println("描述文件解析失败  \{e}")
      return
    }
    Ok(v) => v
  }
  let bytes = match @build.build_document(spec) {
    Err(e) => {
      println("生成失败  \{e}")
      return
    }
    Ok(v) => v
  }
  write_file(args[1], bytes)
  println(
    "已生成  \{args[1]}  \{bytes.length()} 字节  画布 \{spec.width()}×\{spec.height()}  \{spec.items().length()} 条图层指令",
  )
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
