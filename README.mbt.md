# Moon PSD

PSD / PSB 分层图像文档读写引擎，用 [MoonBit](https://www.moonbitlang.com/) 实现。

> 状态：**S0 + S1 已完成**。文件头、四分区、色彩模式数据与图像资源块已可解析，
> `info` 命令能对真实 PSD/PSB 文件打印完整容器信息。91 个测试，
> `check --deny-warn` 零警告。后续按 S2–S8 推进（图层 → 通道 → 合成 → 写盘）。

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
| 图层 | 图层记录、图层树与分组、附加信息块（`luni` / `lsct` / `lyid` / `TySh` / `vmsk` 等） |
| 通道 | Raw / RLE(PackBits) / ZIP / ZIP+预测 四种压缩，位深 1 / 8 / 16 / 32 |
| 合成 | 27 种像素级混合模式 + Pass Through，剪贴蒙版、图层组隔离 |
| 文本与矢量 | EngineData 解析、贝塞尔路径 |
| 写盘 | 从图层树生成合规文件、`parse → write → parse` 往返校验 |
| 校验 | 结构校验器、分级诊断、机器可读输出 |
| CLI | `info`（已实现，打印文件头/分区/资源块）/ `layers` / `dump` / `build` / `check` |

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

**2. 所有命令必须带 `--target js`**

本机 wasm 运行时加载失败，默认（wasm-gc）后端会出现测试崩溃 `0xc0000139`、
`println` 静默丢失。`native` 后端需要系统 C 编译器。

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

## 文档

| 文档 | 内容 |
|---|---|
| [项目申报书](项目申报书.md) | 项目定位、生态空白论证、核心功能范围、预期验收产物、参考边界 |
| [开发计划书](开发计划书.md) | 活动要求对齐、技术前提、目录结构、S0–S8 阶段与提交计划、代码量估算、风险对策 |
| [docs/格式笔记.md](docs/格式笔记.md) | 实测的字段偏移与踩坑记录（S0 起持续补充） |
| [ACCEPTANCE.md](ACCEPTANCE.md) | 每条验收标准 ↔ 可执行命令与结果（随阶段补全） |

## 许可证

[MIT](LICENSE)

本项目依据 Adobe 公开发布的 *Photoshop File Format Specification* 独立实现。
[psd-tools](https://github.com/psd-tools/psd-tools) 仅作为测试参照物（黑盒字段对照），
不参与代码翻译，与本项目无代码衍生关系。
