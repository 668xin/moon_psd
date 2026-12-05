# Moon PSD 开发环境（PowerShell）
#
# 工具链：moon 0.1.20261126 / moonc v1.0.0-rc1+3c0520448（2026-11-26）
#
# 两条约束：
#   1. **不要**设置 MOON_CORE_OVERRIDE。新版会从 ~/.moon/lib/core 自动发现标准库；
#      残留旧的 override（指向 registry 里 0.1.20260714）会让编译器报 10 个错误。
#   2. 本机 wasm 运行时不可用：默认后端下 `moon test` / `moon run` 会崩溃 0xc0000139
#      或直接卡住，`println` 静默丢失。但 `moon check` / `moon build` 在 wasm-gc
#      下正常（仅编译，不运行），因此这里统一带 --target js 以避开运行阶段。
#
# 用法：. .\env.ps1

Remove-Item Env:MOON_CORE_OVERRIDE -ErrorAction SilentlyContinue
$env:PATH = "$HOME\.moon\bin;$env:PATH"

function moon-js { moon @args --target js }

Write-Host "[moon-psd] $((moon version 2>$null) -join ' ')"
Write-Host "[moon-psd] 请使用 'moon <cmd> --target js'（或 moon-js <cmd>）"
