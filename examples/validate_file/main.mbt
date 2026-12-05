///|
/// 示例四：结构校验报告。
///
/// 运行（`tests/fixtures/` 不入库，需先 `python scripts/fetch_fixtures.py`）：
///   moon run examples/validate_file --target js -- tests/fixtures/1layer.psd
extern "js" fn read_file(path : String) -> Bytes =
  #|(path) => new Uint8Array(require("fs").readFileSync(String(path)))

///|
fn main {
  let args = user_args()
  if args.length() == 0 {
    println(
      "用法：moon run examples/validate_file --target js -- <file.psd>",
    )
    return
  }
  let data = read_file(args[0])
  let report = @validate.validate(data)
  println("文件  \{args[0]}")
  println(report.to_text())
  if report.has_errors() {
    println("")
    println("结论：存在结构性错误")
  } else {
    println("")
    println("结论：没有结构性错误")
  }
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
