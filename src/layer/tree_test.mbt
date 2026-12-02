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

///|
/// 带剪贴标志的普通图层。
fn clipped_record(name : String, clipping : Int32) -> Bytes {
  record_with(
    name,
    0,
    [(0, 0L)],
    b"",
    b"",
    [],
    255,
    clipping,
    "norm",
    b"8BIM",
    false,
  )
}

///|
/// 一个基底 + 两个剪贴层构成一条链。
test "clipping_chain" {
  let tree = tree_of(
    [
      clipped_record("Base", 0),
      clipped_record("Clip1", 1),
      clipped_record("Clip2", 1),
      clipped_record("Solo", 0),
    ],
    4,
  )
  let chains = tree.clipping_chains()
  inspect(chains.length(), content="1")
  inspect(chains[0].base().name(), content="Base")
  inspect(chains[0].count(), content="2")
  inspect(chains[0].clipped()[0].name(), content="Clip1")
  inspect(chains[0].clipped()[1].name(), content="Clip2")
  inspect(chains[0].describe(), content="Base <- 2 clipped layer(s)")
}

///|
/// 组节点打断链，组内图层单独成链。
test "clipping_chain_broken_by_group" {
  let tree = tree_of(
    [
      clipped_record("Base", 0),
      group_record("Divider G", 3),
      clipped_record("Inner", 0),
      clipped_record("InnerClip", 1),
      group_record("G", 1),
      clipped_record("Orphan", 1),
    ],
    6,
  )
  let chains = tree.clipping_chains()
  inspect(chains.length(), content="1")
  inspect(chains[0].base().name(), content="Inner")
  inspect(chains[0].count(), content="1")
  inspect(chains[0].clipped()[0].name(), content="InnerClip")
}

///|
/// 没有基底的剪贴层被忽略，不产生空链。
test "clipping_without_base_is_ignored" {
  let tree = tree_of([clipped_record("Lonely", 1)], 1)
  inspect(tree.clipping_chains().length(), content="0")
}
