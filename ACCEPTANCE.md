# 验收对照表

每条验收标准 ↔ 可复现的命令与当前结果。随阶段推进补全。

环境：`moon 0.1.20261126` / `moonc v1.0.0-rc1`，**不设置** `MOON_CORE_OVERRIDE`，
所有命令带 `--target js`（本机 wasm 运行时不可用，见 README）。

## 一、赛事验收九条

| # | 标准 | 验证命令 | 当前结果 |
|---|---|---|---|
| 1 | 以 MoonBit 为主要实现语言 | `find src -name '*.mbt' \| xargs wc -l` | ✅ 3,441 行，全部 `.mbt`；Python 仅用于离线差分脚本 |
| 2 | 仓库公开、提交记录清晰 | `git log --oneline` | 🟡 Gitee 已公开，语义化提交；GitHub 镜像待建 |
| 3 | 结构清晰、能完成声明功能 | `moon check --target js --deny-warn` | ✅ 11 个包单向依赖，零警告 |
| 4 | README 目标/安装/用法/示例可复现 | 按 `README.mbt.md` 逐条执行 | ✅ 含真实输出示例 |
| 5 | CI 覆盖检查、构建、测试 | `.github/workflows/ci.yml` | 🟡 配置就绪，待推 GitHub 后出首条绿灯 |
| 6 | 至少一个可运行示例 | `moon run src/cli --target js -- info <file>` | ✅ 对 7 个真实样本可用 |
| 7 | 测试覆盖核心路径 | `moon test --target js` | ✅ 91/91 通过（S1 末） |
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

## 四、后续阶段

S2 起按开发计划书推进；每阶段结束时在此表追加一节。
