///|
/// 图层树节点。
///
/// 文件里的图层记录是扁平、自下而上的；`lsct` 用两种标记表达层级：
///
/// - 分区类型 3（组边界）出现在组的**底部**，表示「从这里开始是一个组」；
/// - 分区类型 1 / 2（展开 / 折叠的组头）出现在组的**顶部**，表示「组到此结束」。
///
/// 因此树构建必须先遇到 3 才能遇到 1 / 2。组节点在类型 3 处创建，
/// 在类型 1 / 2 处用组头记录替换掉边界记录的元数据（名字、可见性、混合模式等
/// 都在组头上）。
pub struct LayerNode {
  mut record : LayerRecord
  is_group : Bool
  children : Array[LayerNode]
}

///|
/// 构造一个叶子节点。
pub fn LayerNode::leaf(record : LayerRecord) -> LayerNode {
  { record, is_group: false, children: [], }
}

///|
/// 构造一个组节点（先放边界记录，闭合时再替换为组头记录）。
pub fn LayerNode::group(record : LayerRecord) -> LayerNode {
  { record, is_group: true, children: [], }
}

///|
/// 节点对应的图层记录。
pub fn LayerNode::record(self : LayerNode) -> LayerRecord {
  self.record
}

///|
/// 替换节点记录。组闭合时用组头记录替换边界记录。
pub fn LayerNode::set_record(self : LayerNode, record : LayerRecord) -> Unit {
  self.record = record
}

///|
/// 是否为组节点。
pub fn LayerNode::is_group(self : LayerNode) -> Bool {
  self.is_group
}

///|
/// 子节点（叶子节点为空）。
pub fn LayerNode::children(self : LayerNode) -> Array[LayerNode] {
  self.children
}

///|
/// 直接子节点数。
pub fn LayerNode::child_count(self : LayerNode) -> Int32 {
  self.children.length()
}

///|
/// 显示名（优先 Unicode 名）。
pub fn LayerNode::name(self : LayerNode) -> String {
  self.record.display_name()
}

///|
/// 手写 Show：一行摘要。
pub impl Show for LayerNode with fn output(self, logger) {
  if self.is_group {
    logger.write_string(
      "[group] \{self.record.display_name()} (\{self.children.length()} child(ren))",
    )
  } else {
    logger.write_string(self.record.describe())
  }
}

///|
/// 构建好的图层树。
///
/// 分组标记不配对时**不返回错误**，而是降级成文件顺序的平坦列表，
/// 并把原因写进 `diagnostics`。理由是：树形展示是附加价值，
/// 不能因为一个第三方工具的标记错误就让用户连图层列表都看不到。
pub struct LayerTree {
  roots : Array[LayerNode]
  diagnostics : Array[String]
}

///|
/// 从扁平记录构建树。
pub fn LayerTree::build(records : Array[LayerRecord]) -> LayerTree {
  let diagnostics = validate_group_markers(records)
  if diagnostics.length() > 0 {
    let roots : Array[LayerNode] = []
    for record in records {
      roots.push(LayerNode::leaf(record))
    }
    return { roots, diagnostics, }
  }
  let roots : Array[LayerNode] = []
  let stack : Array[LayerNode] = []
  for record in records {
    match record.section_divider() {
      Some(kind) =>
        if kind == @spec.section_divider_bounding {
          stack.push(LayerNode::group(record))
        } else if kind == @spec.section_divider_open_folder ||
          kind == @spec.section_divider_closed_folder {
          match stack.pop() {
            Some(group) => {
              group.set_record(record)
              if stack.length() == 0 {
                roots.push(group)
              } else {
                stack[stack.length() - 1].children().push(group)
              }
            }
            None =>
              // 校验阶段已经保证不会走到这里；保留兜底避免丢层。
              roots.push(LayerNode::leaf(record))
          }
        } else {
          append_leaf(roots, stack, record)
        }
      None => append_leaf(roots, stack, record)
    }
  }
  { roots, diagnostics, }
}

///|
/// 把叶子节点放进当前组或根。
fn append_leaf(
  roots : Array[LayerNode],
  stack : Array[LayerNode],
  record : LayerRecord,
) -> Unit {
  let node = LayerNode::leaf(record)
  if stack.length() == 0 {
    roots.push(node)
  } else {
    stack[stack.length() - 1].children().push(node)
  }
}

///|
/// 检查分组标记是否配对。返回空数组表示结构正常。
fn validate_group_markers(records : Array[LayerRecord]) -> Array[String] {
  let diagnostics : Array[String] = []
  let mut depth = 0
  let mut index = 0
  for record in records {
    match record.section_divider() {
      Some(kind) =>
        if kind == @spec.section_divider_bounding {
          depth = depth + 1
        } else if kind == @spec.section_divider_open_folder ||
          kind == @spec.section_divider_closed_folder {
          if depth == 0 {
            diagnostics.push(
              "layer \{index}: group close without an opening divider",
            )
          } else {
            depth = depth - 1
          }
        }
      None => ()
    }
    index = index + 1
  }
  if depth > 0 {
    diagnostics.push("\{depth} group(s) never closed")
  }
  diagnostics
}

///|
/// 根节点列表（文件顺序）。
pub fn LayerTree::roots(self : LayerTree) -> Array[LayerNode] {
  self.roots
}

///|
/// 根节点数。
pub fn LayerTree::root_count(self : LayerTree) -> Int32 {
  self.roots.length()
}

///|
/// 结构诊断。非空表示已降级为平坦列表。
pub fn LayerTree::diagnostics(self : LayerTree) -> Array[String] {
  self.diagnostics
}

///|
/// 是否发生降级。
pub fn LayerTree::is_degraded(self : LayerTree) -> Bool {
  self.diagnostics.length() > 0
}

///|
/// 节点总数（含组节点）。
pub fn LayerTree::node_count(self : LayerTree) -> Int32 {
  count_nodes(self.roots)
}

///|
/// 叶子节点数（真正的图层数，不含组标记）。
pub fn LayerTree::leaf_count(self : LayerTree) -> Int32 {
  count_leaves(self.roots)
}

///|
/// 统计节点总数。
fn count_nodes(nodes : Array[LayerNode]) -> Int32 {
  let mut total = 0
  for node in nodes {
    total = total + 1 + count_nodes(node.children())
  }
  total
}

///|
/// 统计叶子数。
fn count_leaves(nodes : Array[LayerNode]) -> Int32 {
  let mut total = 0
  for node in nodes {
    if node.is_group() {
      total = total + count_leaves(node.children())
    } else {
      total = total + 1
    }
  }
  total
}

///|
/// 手写 Show。
pub impl Show for LayerTree with fn output(self, logger) {
  if self.is_degraded() {
    logger.write_string(
      "\{self.root_count()} root node(s) (degraded to flat list, \{self.diagnostics.length()} diagnostic(s))",
    )
  } else {
    logger.write_string(
      "\{self.root_count()} root node(s), \{self.leaf_count()} leaf layer(s)",
    )
  }
}

///|
/// 一条剪贴蒙版链：一个基底图层，加上其上方的全部剪贴图层。
///
/// 文件顺序是自下而上，因此 `clipped` 里的第一个元素是紧贴基底的
/// 剪贴层，最后一个是最上层。只有真正带剪贴成员的链才会被返回。
pub struct ClippingChain {
  base : LayerNode
  clipped : Array[LayerNode]
}

///|
/// 基底图层（被剪贴的那一层）。
pub fn ClippingChain::base(self : ClippingChain) -> LayerNode {
  self.base
}

///|
/// 剪贴到基底上的图层，自下而上。
pub fn ClippingChain::clipped(self : ClippingChain) -> Array[LayerNode] {
  self.clipped
}

///|
/// 剪贴图层数（不含基底）。
pub fn ClippingChain::count(self : ClippingChain) -> Int32 {
  self.clipped.length()
}

///|
/// 一行摘要。
pub fn ClippingChain::describe(self : ClippingChain) -> String {
  "\{self.base.name()} <- \{self.clipped.length()} clipped layer(s)"
}

///|
/// 手写 Show，委托 `describe`。
pub impl Show for ClippingChain with fn output(self, logger) {
  logger.write_string(self.describe())
}

///|
/// 每一级兄弟列表里的剪贴蒙版链。
///
/// 剪贴关系只发生在同一级：组节点会打断链，组内图层在组内单独成链。
/// 没有基底可依附的剪贴层（例如文件里第一层就是剪贴层）被忽略。
pub fn LayerTree::clipping_chains(self : LayerTree) -> Array[ClippingChain] {
  let out : Array[ClippingChain] = []
  collect_clipping_chains(self.roots, out)
  out
}

///|
/// 递归收集一级兄弟列表里的剪贴链，并下钻到每个组。
fn collect_clipping_chains(
  nodes : Array[LayerNode],
  out : Array[ClippingChain],
) -> Unit {
  let mut base : LayerNode? = None
  let mut clipped : Array[LayerNode] = []
  for node in nodes {
    if node.is_group() {
      flush_clipping_chain(base, clipped, out)
      base = None
      clipped = []
      collect_clipping_chains(node.children(), out)
    } else if node.record().is_clipping() {
      match base {
        Some(_) => clipped.push(node)
        None => ()
      }
    } else {
      flush_clipping_chain(base, clipped, out)
      base = Some(node)
      clipped = []
    }
  }
  flush_clipping_chain(base, clipped, out)
}

///|
/// 把当前链写入结果；没有剪贴成员的空链直接丢弃。
fn flush_clipping_chain(
  base : LayerNode?,
  clipped : Array[LayerNode],
  out : Array[ClippingChain],
) -> Unit {
  match base {
    Some(node) => if clipped.length() > 0 { out.push({ base: node, clipped, }) }
    None => ()
  }
}
