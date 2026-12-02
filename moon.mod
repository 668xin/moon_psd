// Moon PSD — PSD / PSB 分层图像文档读写引擎
//
// 重要：preferred_target 必须为 "js"。
// 本机 wasm 运行时（moonrun.exe）加载失败，导致：
//   1. moon test 崩溃（exit code 0xc0000139 / STATUS_ENTRYPOINT_NOT_FOUND）
//   2. moon run 默认后端 println 输出静默丢失（CLI 无法工作）
//   3. moon new 崩溃（故脚手架为手工搭建）
// js 后端下 check / build / test / run 全部正常。
// native 后端需要系统 C 编译器（本机未安装）。
//
// 注意：不要设置 MOON_CORE_OVERRIDE。1.0 RC 会从 ~/.moon/lib/core 自动发现核心库，
// 残留旧值（指向 registry 里 0.1.20260714）会让编译器报 10 个错误。

name = "aoliaoxiaoxin/moon_psd"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://gitee.com/aoliaoxiaoxin/moon_psd"

license = "MIT"

keywords = [
  "psd",
  "psb",
  "photoshop",
  "image",
  "layered-document",
  "parser",
  "binary-format",
  "graphics",
]

preferred_target = "js"

description = "PSD/PSB layered image document read-write engine for MoonBit: parses file header, image resources, layer tree, channel compression (Raw/RLE/ZIP) and generates spec-conformant Photoshop files."
