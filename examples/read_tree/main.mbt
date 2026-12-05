///|
/// 示例一：读取 PSD / PSB 并打印图层树。
///
/// 运行（`tests/fixtures/` 不入库，需先 `python scripts/fetch_fixtures.py`）：
///   moon run examples/read_tree --target js -- tests/fixtures/group.psd
extern "js" fn read_file(path : String) -> Bytes =
  #|(path) => new Uint8Array(require("fs").readFileSync(String(path)))

///|
fn main {
  let args = user_args()
  if args.length() == 0 {
    println("用法：moon run examples/read_tree --target js -- <file.psd>")
    return
  }
  let path = args[0]
  let data = read_file(path)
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
  println(
    "\{path}  \{if header.is_psb() { "PSB" } else { "PSD" }}  \{header.width}×\{header.height}  \{info.layer_info().layers().length()} 条记录",
  )
  let tree = @layer.LayerTree::build(info.layer_info().layers())
  print_nodes(tree.roots(), 0)
  println("")
  println("实际图层  \{tree.leaf_count()} 个")
}

///|
fn print_nodes(nodes : Array[@layer.LayerNode], depth : Int32) -> Unit {
  for node in nodes {
    let record = node.record()
    let indent = "  ".repeat(depth)
    if node.is_group() {
      println("\{indent}[组] \{record.display_name()}")
    } else {
      println(
        "\{indent}- \{record.display_name()}  \{record.rect().describe()}  \{if record.is_visible() { "可见" } else { "隐藏" }}",
      )
    }
    print_nodes(node.children(), depth + 1)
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
