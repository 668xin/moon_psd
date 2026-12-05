# Moon PSD

PSD / PSB 分层图像文档读写引擎，用 [MoonBit](https://www.moonbitlang.com/) 实现。

仓库：[GitHub](https://github.com/668xin/moon_psd)

## 安装

```bash
moon add 668xin/moon_psd
```

已发布到 mooncakes.io：`668xin/moon_psd@0.1.8`。

> 状态：**S0–S8 已完成**。文件头、四分区、色彩模式数据、图像资源块、
> 图层记录与图层树、蒙版结构与附加信息块已可解析，Raw / RLE / ZIP / ZIP+预测
> 四种通道压缩与 1/8/16/32 位深已可解码；图层蒙版（含 `-3` 真实蒙版）、27 种混合模式
> 与合成管线（剪贴、组隔离、可见性、画布裁剪）已接入库层；
> RGB / CMYK / Lab / Gray 互转、Adobe 描述符、EngineData 与文字图层（`TySh`）、
> 矢量蒙版路径（`vmsk`）也已可解析；
> **写盘器**可按解析结果往返写回，也能从零创建像素图层、图层组、文字图层与调整图层；
> **校验器**按 error / warning / info 分级列出结构问题，并支持两份文件的结构差分与
> 像素级往返校验；
> `info` / `layers` / `channels` / `check` / `diff` / `dump` / `build` / `roundtrip` / `rewrite` / `bench`
> 已全部接入，均支持 `--json`。
> 263 个测试，`check --deny-warn` 零警告；127 个 psd-tools 真实样本全部解析、
> 校验与往返通过，字段级对照无差异（见 [真实样本报告](docs/真实样本报告.md)）。

## 这是什么

PSD 不是一张位图，而是一份**带有图层树、蒙版、混合模式、调整图层、文本引擎数据和矢量路径的复合文档**。
Moon PSD 的目标是让 MoonBit 程序能够原生地打开、解析、合成并生成 Photoshop 原生格式文件。

生态现状：对 mooncakes.io 全量 4,184 个模块做多同义词交叉检索，`photoshop`、`psd`、
`blend mode`、`layer mask`、`adjustment layer` 全部 0 命中。已有的图像库
（PNG / JPEG / GIF / WebP / TIFF 等）都是扁平位图模型，没有任何一个具备图层概念。
本项目补的是「分层文档」这一层。

## 能力范围

| 层 | 内容 |
|---|---|
| 容器 | 文件头解析、四分区（Color Mode / Image Resources / Layer and Mask / Image Data）、PSD 与 PSB 双格式 |
| 图层 | ✅ 图层记录、图层树与分组、图层蒙版结构、剪贴蒙版链、附加信息块（`luni` / `lsct` / `lyid` / `TySh` / `vmsk` 等）、`Lr16`/`Lr32` 回退 |
| 通道 | ✅ Raw / RLE(PackBits) / ZIP / ZIP+预测 四种压缩，位深 1 / 8 / 16 / 32，解码与编码 |
| 蒙版 | ✅ 用户蒙版 / 真实用户蒙版通道按蒙版矩形解码，反相、停用与默认颜色 |
| 合成 | ✅ 27 种像素级混合模式 + Pass Through，剪贴蒙版、组隔离、蒙版接入、画布裁剪 |
| 文本与矢量 | EngineData 解析、贝塞尔路径 |
| 写盘 | 从图层树生成合规文件、像素层 / 组 / 文字层 / 调整层创建、`parse → write → parse` 往返校验 |
| 校验 | 结构校验器、分级诊断、机器可读输出、像素级往返比对 |
| CLI | ✅ `info` / `layers` / `channels` / `check` / `diff` / `dump` / `build` / `roundtrip` / `rewrite` / `bench`，全部支持 `--json` |

明确不做：图层效果渲染、3D 图层、视频图层、Photoshop 专有色彩管理引擎。

## 环境要求

本机实测的工具链版本：

| 组件 | 版本 |
|---|---|
| `moon` | `0.1.20261126` |
| `moonc` | `v1.0.0-rc1` 或更高 |

### 两个必须注意的点

**1. 不要设置 `MOON_CORE_OVERRIDE`**

1.0 RC 会从 `~/.moon/lib/core` 自动发现核心库。残留旧版留下的
`MOON_CORE_OVERRIDE`（指向 registry 里的旧核心库）会让编译器读到不匹配的核心库，
直接报 10 个错误，典型如 `There is no method ge in trait Compare`。

**2. 运行与测试必须带 `--target js`**

本机 wasm 运行时加载失败：默认（wasm-gc）后端下 `moon test` / `moon run` 会崩溃
（`0xc0000139`）或直接卡住不输出，`println` 也会静默丢失。`native` 后端需要系统 C 编译器。

但**编译**不受影响：`moon check --target wasm-gc` 与 `moon build --target wasm-gc`
实测都能通过（库层不做文件 IO、不依赖宿主）。只有 `src/cli` 与 4 个示例通过
`extern "js"` 调宿主 `fs`，因此它们的 `moon.pkg` 声明了 `supported_targets = "+js"`，
其它后端会直接跳过这些包而不是「编译通过、运行期崩溃」。

```bash
source env.sh      # bash
. .\env.ps1        # PowerShell
```

两个脚本都会主动清除 `MOON_CORE_OVERRIDE` 并提供 `moon-js` 包装函数。

## 构建与测试

```bash
moon check --target js
moon build --target js
moon test  --target js
moon fmt   --check
```

## 获取真实样本（可选）

`tests/fixtures/` **不随仓库分发**（约 26 MB 二进制，版权归各样本作者），已写进 `.gitignore`，
所以全新克隆里没有样本。单元测试不依赖它们（只用手工拼出的字节），`moon test` 可直接跑通；
真实样本回归需要自己下载：

```bash
python scripts/fetch_fixtures.py   # 拉取 psd-tools 语料到 tests/fixtures/
python scripts/corpus.py           # 127 样本解析 / 校验 / 往返，并重写 docs/真实样本报告.md
```

没有样本时，用描述文件现场生成一个来体验全部命令：

```bash
moon run src/cli --target js -- build examples/specs/demo.txt sample.psd
moon run src/cli --target js -- info sample.psd
```

## 快速开始

`info` 命令读一份 PSD/PSB，打印文件头、四分区偏移与长度、色彩模式数据、资源块清单：

```bash
moon run src/cli --target js -- info sample.psb
```

输出示例（真实文件 `1layer.psb`）：

```
文件      sample.psb
大小      26636 字节
格式      PSB (版本 2)
画布      101 × 55
通道      3
位深      Bit8
色彩模式  Rgb

分区
  Color Mode Data       偏移        30   长度 0
  Image Resources       偏移        34   长度 19232
  Layer and Mask Info   偏移     19274   长度 3888
  Image Data            偏移     23162   长度 3474

图像资源      25 个块
   1005  ResolutionInfo     -             72 x 72 ppi
   1036  Thumbnail          -             101x55 JPEG, 2256 byte(s)
   1057  VersionInfo        -             Adobe Photoshop -> Adobe Photoshop CC 2017 (v1)
  ...
```

`layers` 命令解析 Layer and Mask 分区，打印图层树（自下而上）与每层摘要：

```bash
moon run src/cli --target js -- layers group.psd
```

输出示例（真实文件 `group.psd`）：

```
图层记录    4 条（含组标记）
图层来源    Layer Info 分区
全局蒙版    none
附加信息块  2 个

实际图层    2 个

图层树（自下而上）
- Background  100x200 at (0, 0)  可见  混合 [norm]  255/255  3 通道
[组] Group 1  可见  混合 [norm]  255/255  4 通道  1 子项
  - Shape 1  41x74 at (25, 24)  可见  混合 [norm]  255/255  4 通道
```

加 `--tags` 会逐层展开附加信息块：

```bash
moon run src/cli --target js -- layers group.psd --tags
```

```
图层树（自下而上）
- Background  100x200 at (0, 0)  可见  混合 [norm]  255/255  3 通道
  · luni "Background"  ·  unicode name
  · lyid 2  ·  layer id
[组] Group 1  可见  混合 [norm]  255/255  4 通道  1 子项
  · luni "Group 1"  ·  unicode name
  · lsct open folder  ·  section divider
```

分组标记不配对时不会报错：树会降级成文件顺序的平坦列表，并打印诊断。
16/32 位文档把图层数据放在 `Lr16` / `Lr32` 块里时也能自动回退读取。

`channels` 命令解码每层的颜色与透明通道，每行打印通道名、压缩方式、图层尺寸、
解码后字节数与样本 `min / max / mean`：

```bash
moon run src/cli --target js -- channels sample.psd
```

通道数据以 2 字节压缩方式开头：Raw 直通、RLE 按行做 PackBits、
ZIP 整块解压、ZIP+预测解压后再按行还原 delta；尺寸为 0 的通道（形状层常见）
直接返回空数据。蒙版通道（-2 / -3）按**蒙版矩形**解码，尺寸与图层矩形通常不同；
只有蒙版头、没有通道数据时标记为「空蒙版」。

## 合成 API

`src/composite` 把图层树压成 RGBA 画布，`src/blend` 提供 28 个模式键的纯函数实现，
`src/mask` 负责蒙版取样。库里只处理 `Bytes` 与 `Double`，不做文件 IO：

```moonbit
let result = @composite.composite(
  layer_info,               // @layer.LayerInfo
  header.width,             // 画布宽
  header.height,            // 画布高
  header.depth,             // @spec.Depth
  header.is_psb(),
  @composite.CompositeOptions::default(),
)
match result {
  Ok(rendered) => {
    let bytes = rendered.canvas().to_rgba8()   // RGBA8，长度 = 宽 × 高 × 4
    println("\{rendered.drawn_layers()} 层参与合成，\{bytes.length()} 字节")
    for warning in rendered.warnings() {
      println(warning)
    }
  }
  Err(e) => println("合成失败  \{e}")
}
```

默认画布像素上限 4,194,304（2048 × 2048），超过时返回 `Err` 而不是耗尽内存。
当前简化：调整层 / 文字层按「像素数据无关」跳过，不做效果渲染；图层组蒙版只给警告；
`Mtrn` / `Mt16` / `Mt32` 是合并结果，不参与逐层合成。文件没有图层记录时画布保持全透明，
并在 `warnings()` 里说明原因（合并图像在 Image Data 分区，本函数按职责不读）。
**位深与色彩**：`to_rgba8()` 把样本按位深线性缩放到 0–255（1 位按位取 0/1，16 位除以 65535，
32 位浮点直接乘 255 并钳位），**不套 sRGB 传输曲线、不做 ICC 转换**。因此 32 位浮点文档
导出成 PNG 会比 Photoshop 显示得更暗——这与 psd-tools 的 `composite(apply_icc=False)`
逐像素一致（实测最大差 1）；要拿到显示效果，需自行对线性值套传递函数（例如 psd-tools
`apply_icc=True` 的结果）。

## 校验、导出与生成

`check` 只读不修，按 error / warning / info 分级列出结构问题，每条带字段、偏移与规则代号
（`validate` 是同义命令）：

```bash
moon run src/cli --target js -- check sample.psd
moon run src/cli --target js -- check sample.psd --json
```

```text
moon_psd validate

文件      sample.psd
[info] layers[0] @ 0 (layer/alpha): 缺少 -1 透明通道
共 1 条：error 0，warning 0，info 1
```

`diff` 比较两份文件的结构，输出 Markdown 表格（头部、分区长度、资源 ID、图层摘要）：

```bash
moon run src/cli --target js -- diff before.psd after.psd
```

```text
# PSD 差分报告

- 左：before.psd
- 右：after.psd
- 差异：1 项

| 字段 | 左 | 右 |
|---|---|---|
| header.width | 100 | 120 |
```

所有命令的退出码：`0` 表示成功；`1` 表示命令没能完成（找不到文件、解析失败、写盘失败、
参数不合法），或 `check` 发现结构性错误——CI 里可以直接用 `check` 当门禁。

`dump` 把某一层的像素（含蒙版）解码成 PNG。序号是图层记录顺序，从 0 开始
（32 位文档按线性值映射到 8 位，见上一节「位深与色彩」）：

```bash
moon run src/cli --target js -- dump sample.psd 0 out.png
```

`build` 从纯文本描述文件生成 PSD / PSB，支持像素图层、图层组、文字图层与调整图层：

```bash
moon run src/cli --target js -- build examples/specs/demo.txt out.psd
```

描述文件一行一条指令，`#` 后是注释，名字与文字可用双引号：

```text
canvas 200 150          # 画布尺寸（必须）
mode rgb                # rgb | gray
format psd              # psd | psb
depth 8                 # 目前只支持 8；读取侧支持 1 / 8 / 16 / 32
background 24 24 24     # 合并图像底色；给 4 个分量即带 alpha

layer "Background" 0 0 200 150 24 24 24 255 opacity=255 blend=norm
group "Group 1" open
layer "Red" 20 20 70 70 220 40 40 255 opacity=200 blend=mul
endgroup
text "Title" 10 10 180 40 "Moon PSD" font=Arial size=28 color=255,255,255
adjustment "Brightness" 0 0 200 150 kind=brightness brightness=20 contrast=10
```

坐标统一是「左上角 x y + 宽高 w h」。可选的 `hidden` / `clipping` 分别对应隐藏与剪贴。
`blend=` 只接受 PSD 的混合键（`norm`、`mul`、`scrn`、`hLit`、`sLit` 等，
完整集合见 `src/build/build.mbt`）；拼错会直接报错，避免生成打不开的文件。

`roundtrip` 执行 `parse → write → parse`，同时比对结构字段与逐通道像素：

```bash
moon run src/cli --target js -- roundtrip sample.psd
moon run src/cli --target js -- roundtrip sample.psd --json
```

`rewrite` 只做解析与重写，不比对，适合把文件「洗」成规范布局：

```bash
moon run src/cli --target js -- rewrite sample.psd clean.psd
```

`bench` 在进程内重复解析与重写，报告平均耗时，避免把 Node 启动时间算进去：

```bash
moon run src/cli --target js -- bench sample.psd 10
```

四个可运行示例在 `examples/`：读图层树、导出图层 PNG、从描述文件生成、结构校验报告。
前两个与第四个需要 `tests/fixtures/` 里的样本（先运行 `python scripts/fetch_fixtures.py`），
第三个只用仓库内的 `examples/specs/demo.txt`。

```bash
moon run examples/read_tree --target js -- tests/fixtures/group.psd
moon run examples/export_layer --target js -- tests/fixtures/2layers.psd 1 out.png
moon run examples/build_document --target js -- examples/specs/demo.txt out.psd
moon run examples/validate_file --target js -- tests/fixtures/1layer.psd
```

## 写盘 API

`src/writer` 有两层：图层栈负责「造」，`Document` 负责「拼分区」。

```moonbit
let layer = @writer.LayerSpec::new("背景", 0, 0, 2, 2)
layer.set_opacity(200)
let _ = layer.set_rgba8(rgba)            // 2×2×4 字节，拆成 R/G/B/A 四个 Raw 通道
let stack = @writer.LayerStack::new()
stack.add(layer)
let layer_and_mask = stack.to_bytes(false)   // PSB 传 true
let image = @writer.raw_image_data(@writer.split_rgba8(rgba, 2, 2))
let doc = @writer.Document::new(
  @header.FileHeader::new(1, 4, 2, 2, @spec.Depth::Bit8, @spec.ColorMode::Rgb),
  b"", [], Some(layer_and_mask), image,
)
let bytes = doc.to_bytes()
```

往返写回时，把解析出的分区内容交给 `Document::new`；图层与资源由
`write_layer_and_mask` / `resources_bytes` 重新序列化，所有长度字段现算。
图层组用 `LayerStack::begin_group(name, open)` / `end_group()` 成对写入；
文字层与调整层有专用入口：

```moonbit
stack.begin_group("文字与调整", true)
stack.add(@writer.LayerSpec::new_text(
  "标题", "Moon PSD", "Arial", 28.0, 8, 8, 192, 48, 1.0, 1.0, 1.0,
))
stack.add(@writer.LayerSpec::new_adjustment(
  "亮度", 0, 0, 200, 150,
  @writer.AdjustmentKind::BrightnessContrast(20, 10),
))
stack.end_group()
```

`new_text` 生成 `TySh`（描述符 + EngineData），`new_adjustment` 支持
`SolidColor`（`SoCo`）与 `BrightnessContrast`（`brit`）。写出的文件已用
psd-tools 1.27.0 打开验证：图层种类、数量、名称、可见性、不透明度、混合模式与边界一致。

## 色彩、文本与矢量 API

`src/colorspace` 是纯函数，输入输出统一用 0–1 的归一化分量，不关心存储位深：

```moonbit
let (l, a, b) = @colorspace.rgb_to_lab(1.0, 0.0, 0.0)   // ≈ (53.24, 80.09, 67.20)
let (r, g, b) = @colorspace.lab_to_rgb(l, a, b)
let (c, m, y, k) = @colorspace.rgb_to_cmyk(0.2, 0.4, 0.6)
let gray = @colorspace.rgb_to_gray(0.5, 0.5, 0.5)
```

`src/text` 解析 `TySh`：文字内容、逐段样式（字号 / 字距 / 行距 / 颜色）、
字体列表、变换矩阵与包围盒。`src/descriptor` 是它依赖的通用描述符解析器，
`src/vector` 复用它解析 `vscg` 描边，并独立解析 `vmsk` 的 8.24 定点贝塞尔路径。

```moonbit
match @text.TypeTool::from_record(record) {
  Ok(Some(tool)) => {
    println(tool.text().unwrap_or(""))
    println(tool.style_values("FontSize"))
    let (left, top, right, bottom) = tool.bounds()
  }
  _ => ()
}
match @vector.VectorPath::from_record(record) {
  Ok(Some(path)) => println(path.subpaths().length())
  _ => ()
}
```

## 文档

| 文档 | 内容 |
|---|---|
| [docs/格式笔记.md](docs/格式笔记.md) | 实测的字段偏移与踩坑记录 |
| [docs/真实样本报告.md](docs/真实样本报告.md) | 127 个 psd-tools 样本的解析、校验、往返与字段对照结果 |
| [docs/性能基准.md](docs/性能基准.md) | 解析 / 写盘耗时，与 psd-tools 的量级对比 |

## 许可证

[MIT](LICENSE)

本项目依据 Adobe 公开发布的 *Photoshop File Format Specification* 独立实现。
[psd-tools](https://github.com/psd-tools/psd-tools) 仅作为测试参照物（黑盒字段对照），
不参与代码翻译，与本项目无代码衍生关系。
