# 验收对照表

每条验收标准 ↔ 可复现的命令与当前结果。随阶段推进补全。

环境：`moon 0.1.20261126` / `moonc v1.0.0-rc1`，**不设置** `MOON_CORE_OVERRIDE`，
所有命令带 `--target js`（本机 wasm 运行时不可用，见 README）。

## 一、赛事验收九条

| # | 标准 | 验证命令 | 当前结果 |
|---|---|---|---|
| 1 | 以 MoonBit 为主要实现语言 | `find src -name '*.mbt' \| xargs wc -l` | ✅ 6,853 行（非空），全部 `.mbt`；Python 仅用于离线差分脚本 |
| 2 | 仓库公开、提交记录清晰 | `git log --oneline` | ✅ Gitee + GitHub 双远程同步，语义化提交 |
| 3 | 结构清晰、能完成声明功能 | `moon check --target js --deny-warn` | ✅ 12 个包单向依赖，零警告 |
| 4 | README 目标/安装/用法/示例可复现 | 按 `README.mbt.md` 逐条执行 | ✅ 含真实输出示例 |
| 5 | CI 覆盖检查、构建、测试 | `.github/workflows/ci.yml` | ✅ Ubuntu / Windows / macOS 三平台全绿 |
| 6 | 至少一个可运行示例 | `moon run src/cli --target js -- info <file>` / `layers <file>` | ✅ 对 12 个真实样本可用 |
| 7 | 测试覆盖核心路径 | `moon test --target js` | ✅ 143/143 通过（S2 末） |
| 8 | 发布到 mooncakes.io | `moon publish` | ⬜ 待 S2 后发布首个可用版本 |
| 9 | OSI 认可许可证 | `cat LICENSE` | ✅ MIT |

## 二、S0 完成判据

| 项 | 命令 | 结果 |
|---|---|---|
| 编译零警告 | `moon check --target js --deny-warn` | ✅ |
| 测试全绿 | `moon test --target js` | ✅ 31/31 |
| 格式一致 | `moon fmt --check` | ✅ |
| 全新克隆可构建 | `git clone … && moon check --target js` | ✅ |

## 三、S1 完成判据

| 项 | 命令 | 结果 |
|---|---|---|
| 编译零警告 | `moon check --target js --deny-warn` | ✅ |
| 测试全绿 | `moon test --target js` | ✅ 91/91 |
| 格式一致 | `moon fmt --check` | ✅ |
| 真实文件可解析 | `moon run src/cli --target js -- info <file>` | ✅ 7/7 样本，分区零残余 |
| PSB 8 字节长度字段 | 同上，输入 `1layer.psb` | ✅ Layer and Mask 长度 3888，图像数据 3474，合计吻合文件大小 |
| 非法输入被拒绝 | `moon test` 中 `reject_*` 用例 | ✅ 签名 / 版本 / 位深 / 色彩模式 / 截断 / 超长长度字段 |
| 写盘往返一致 | `write_roundtrip_is_byte_identical` | ✅ 26 字节文件头逐字节相等 |

### S1 的真实样本对照结果

| 样本 | 格式 | 画布 | 位深 | 分区（CM / IR / LM / IMG） | 资源块 |
|---|---|---|---|---|---|
| `1layer.psd` | PSD | 101×55 | 8 | 0 / 42 / 3249 / 3147 | 2 |
| `1layer.psb` | PSB | 101×55 | 8 | 0 / 19232 / 3888 / 3474 | 25 |
| `2layers.psd` | PSD | 101×55 | 8 | 0 / 42 / 8394 / 5702 | 2 |
| `16bit5x5.psd` | PSD | 5×5 | 16 | 0 / 21098 / 1304 / 152 | 28 |
| `32bit.psd` | PSD | 100×150 | 32 | 74 / 18996 / 83044 / 180002 | 27 |
| `adjustment-mask.psd` | PSD | 512×512 | 8 | 0 / 21656 / 23176 / 15362 | 27 |
| `copy.psd` | PSD | 101×55 | 8 | 0 / 42 / 3249 / 3147 | 2 |

每个样本的「文件头 + 各分区长度字段 + 各分区数据 + 图像数据」都恰好等于文件大小，
说明四个分区的偏移计算没有一处错位。

## 四、S2 完成判据

| 项 | 命令 | 结果 |
|---|---|---|
| 编译零警告 | `moon check --target js --deny-warn` | ✅ 12 个包 |
| 测试全绿 | `moon test --target js` | ✅ 143/143 |
| 格式一致 | `moon fmt --check` | ✅ |
| 图层记录解析 | `moon run src/cli --target js -- layers <file>` | ✅ 12 个真实样本 |
| 图层树与分组 | 同上，输入 `group.psd` / `hidden-groups.psd` / `empty-group.psd` | ✅ 层级、可见性、空组正确 |
| 标记不配对降级 | 同上，输入 `broken-groups.psd` | ✅ 不崩，按平坦列表或可配对部分输出 |
| 16/32 位回退 | 同上，输入 `16bit5x5.psd` / `32bit.psd` | ✅ 从 `Lr16` / `Lr32` 恢复图层 |
| PSB 8 字节通道长度 | 同上，输入 `1layer.psb` / `group.psb` | ✅ |
| 未知附加信息块透传 | 单元测试 `unknown_tag_is_preserved` | ✅ |
| 附加块补齐差异 | 单元测试 `tagged_block_padding_4` / `unpadded_block_is_accepted` | ✅ 补齐与不补齐两种文件都能解析 |
| 图层蒙版结构 | 单元测试 `parse_basic_mask` / `real_mask_rect` / `mask_parameters` | ✅ 矩形、默认色、标志位、真实头、参数块 |
| 附加信息块分类 | 单元测试 `tag_kind_dispatch` / `tag_numeric_accessors` | ✅ 16 类 tag + 未知透传 |
| 剪贴蒙版链 | 单元测试 `clipping_chain` / `clipping_chain_broken_by_group` | ✅ 基底、连续剪贴层、组打断 |
| 附加块展开 | `moon run src/cli --target js -- layers <file> --tags` | ✅ 逐层打印分类与摘要 |

### S2 的真实样本对照结果

| 样本 | 格式 | 图层记录 | 实际图层 | 关键验证 |
|---|---|---|---|---|
| `1layer.psd` | PSD | 1 | 1 | Unicode 名 `Фон`、3 通道 |
| `1layer.psb` | PSB | 1 | 1 | PSB 8 字节长度、2 个分区附加块 |
| `2layers.psd` | PSD | 2 | 2 | 第二层 85×46、4 通道 |
| `16bit5x5.psd` | PSD | 3 | 3 | 主 Layer Info 为空，从 `Lr16` 恢复 |
| `32bit.psd` | PSD | 2 | 2 | 从 `Lr32` 恢复，形状层 0×0 |
| `adjustment-mask.psd` | PSD | 2 | 2 | 调整层 5 通道、带蒙版、全局蒙版 |
| `group.psd` | PSD | 4 | 2 | 组 + 子层，2 个分区附加块 |
| `group.psb` | PSB | 4 | 2 | PSB 组结构，子层带蒙版 |
| `empty-group.psd` | PSD | 3 | 1 | 空组 0 子项 |
| `hidden-groups.psd` | PSD | 7 | 3 | 组可见性隐藏正确传递 |
| `broken-groups.psd` | PSD | 6 | 2 | 附加块补齐不一致时仍可解析 |
| `hidden-groups.psb` | PSB | 7 | 3 | PSB 组结构、隐藏组、子层蒙版 |

## 五、后续阶段

S3 起按开发计划书推进；每阶段结束时在此表追加一节。
