///|
/// 图层树构建测试。
///
/// 文件顺序是自下而上：组边界（3）在组底，组头（1 / 2）在组顶。
/// 这里用嵌套组把「先 3 后 1 / 2」的配对规则钉死。

///|
/// 从扁平记录构建树。
fn tree_of(records : Array[Bytes], count : Int32) -> @layer.LayerTree {
  let info = parse_info(layer_info(records, count, b"", false))
  @layer.LayerTree::build(info.layers())
}

///|
/// 没有分组标记时，每一层都是根节点。
test "flat_layers" {
  let tree = tree_of([simple_record("A", 0, 1), simple_record("B", 0, 1)], 2)
  inspect(tree.is_degraded(), content="false")
  inspect(tree.root_count(), content="2")
  inspect(tree.leaf_count(), content="2")
  inspect(tree.roots()[0].name(), content="A")
  inspect(tree.roots()[1].name(), content="B")
}

///|
/// 两层嵌套组：A、G1(B、G2(C))。
test "nested_groups" {
  let tree = tree_of(
    [
      simple_record("A", 0, 1),
      group_record("Divider G1", 3),
      simple_record("B", 0, 1),
      group_record("Divider G2", 3),
      simple_record("C", 0, 1),
      group_record("G2", 2),
      group_record("G1", 1),
    ],
    7,
  )
  inspect(tree.is_degraded(), content="false")
  inspect(tree.root_count(), content="2")
  inspect(tree.leaf_count(), content="3")
  inspect(tree.node_count(), content="5")
  inspect(tree.roots()[0].name(), content="A")
  inspect(tree.roots()[1].name(), content="G1")
  inspect(tree.roots()[1].is_group(), content="true")
  inspect(tree.roots()[1].child_count(), content="2")
  inspect(tree.roots()[1].children()[0].name(), content="B")
  inspect(tree.roots()[1].children()[1].name(), content="G2")
  inspect(tree.roots()[1].children()[1].is_group(), content="true")
  inspect(tree.roots()[1].children()[1].children()[0].name(), content="C")
}

///|
/// 组头先出现（缺边界标记）时降级为平坦列表并给出诊断。
test "unmatched_group_close_degrades" {
  let tree = tree_of([group_record("Bad", 1)], 1)
  inspect(tree.is_degraded(), content="true")
  inspect(tree.diagnostics().length(), content="1")
  inspect(tree.root_count(), content="1")
  inspect(tree.roots()[0].is_group(), content="false")
  inspect(tree.roots()[0].name(), content="Bad")
}

///|
/// 边界标记没有对应组头时同样降级。
test "unmatched_group_open_degrades" {
  let tree = tree_of([group_record("Open", 3)], 1)
  inspect(tree.is_degraded(), content="true")
  inspect(tree.diagnostics().length(), content="1")
  inspect(tree.root_count(), content="1")
  inspect(tree.roots()[0].is_group(), content="false")
}

///|
/// 空组也是合法结构（有边界也有组头，只是没有子层）。
test "empty_group" {
  let tree = tree_of([group_record("Empty", 3), group_record("Empty", 1)], 2)
  inspect(tree.is_degraded(), content="false")
  inspect(tree.root_count(), content="1")
  inspect(tree.roots()[0].is_group(), content="true")
  inspect(tree.roots()[0].child_count(), content="0")
  inspect(tree.leaf_count(), content="0")
}
