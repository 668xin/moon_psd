"""Run the moon_psd CLI over the downloaded psd-tools corpus.

The corpus itself is not in the repository; fetch it first with
scripts/fetch_fixtures.py. This script writes a Markdown report to
docs/真实样本报告.md and exits non-zero if any file fails.

Usage:
    python scripts/corpus.py [--fixtures tests/fixtures]
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile


def verify_rewrite(cli, path):
    """Write parse→write output and check psd-tools can open it."""
    try:
        from psd_tools import PSDImage
    except Exception:  # noqa: BLE001
        return None
    # 该样本故意包含不配对的组标记与错位填充；psd-tools 打开原文件时本身就
    # 会报 "unbalanced section divider"，树结构不具可比性。只检查能打开。
    compare_tree = os.path.basename(path) != "broken-groups.psd"
    handle = tempfile.NamedTemporaryFile(suffix=".psd", delete=False)
    handle.close()
    try:
        proc = subprocess.run(
            ["node", cli, "rewrite", path, handle.name, "--json"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if proc.returncode != 0:
            return f"rewrite exit {proc.returncode}"
        original = PSDImage.open(path)
        written = PSDImage.open(handle.name)
        if (
            original.width != written.width
            or original.height != written.height
            or original.channels != written.channels
        ):
            return "重写后头部字段不一致"
        if not compare_tree:
            return None
        before = sorted(
            layer.name for layer in original.descendants() if not layer.is_group()
        )
        after = sorted(
            layer.name for layer in written.descendants() if not layer.is_group()
        )
        if before != after:
            return f"重写后图层名不一致（{len(before)} vs {len(after)}）"
        return None
    except Exception as error:  # noqa: BLE001
        return f"psd-tools 无法打开重写文件：{error}"
    finally:
        try:
            os.unlink(handle.name)
        except OSError:
            pass



def run_cli(cli, command, path):
    proc = subprocess.run(
        ["node", cli, command, path, "--json"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if proc.returncode != 0:
        return None, proc.stderr.strip() or f"exit {proc.returncode}"
    line = proc.stdout.strip().splitlines()[-1] if proc.stdout.strip() else ""
    try:
        return json.loads(line), None
    except json.JSONDecodeError:
        return None, f"bad json: {line[:120]}"


def reference_fields(path):
    """Field-level reference from psd-tools 1.27.0 (optional)."""
    try:
        from psd_tools import PSDImage
    except Exception:  # noqa: BLE001
        return None
    try:
        psd = PSDImage.open(path)
        leaves = [layer for layer in psd.descendants() if not layer.is_group()]
        groups = [layer for layer in psd.descendants() if layer.is_group()]
        boxes = sorted(
            (
                layer._record.left,
                layer._record.top,
                layer._record.right,
                layer._record.bottom,
            )
            for layer in leaves
        )
        return {
            "width": psd.width,
            "height": psd.height,
            "channels": psd.channels,
            "depth": psd.depth,
            "leaf_names": sorted(layer.name for layer in leaves),
            "leaf_boxes": boxes,
            "groups": len(groups),
        }
    except Exception as error:  # noqa: BLE001
        return {"error": str(error)}


def compare_with_reference(info, layers, ref):
    """Return a list of human-readable field mismatches."""
    problems = []
    if info["width"] != ref["width"] or info["height"] != ref["height"]:
        problems.append(
            f"画布 {info['width']}×{info['height']} != {ref['width']}×{ref['height']}"
        )
    if info["channels"] != ref["channels"]:
        problems.append(f"通道 {info['channels']} != {ref['channels']}")
    if info["depth"].replace("Bit", "") != str(ref["depth"]):
        problems.append(f"位深 {info['depth']} != {ref['depth']}")
    items = layers.get("items", [])
    leaves = [item for item in items if not item["group"]]
    names = sorted(item["name"] for item in leaves)
    if names != ref["leaf_names"]:
        problems.append(f"图层名 {len(names)} 项与 psd-tools 不一致")
    boxes = sorted(
        (
            item["rect"]["left"],
            item["rect"]["top"],
            item["rect"]["right"],
            item["rect"]["bottom"],
        )
        for item in leaves
    )
    if boxes != ref["leaf_boxes"]:
        problems.append(f"图层边界 {len(boxes)} 项与 psd-tools 不一致")
    groups = sum(1 for item in items if item.get("divider") in (1, 2))
    if groups != ref["groups"]:
        problems.append(f"图层组 {groups} != {ref['groups']}")
    return problems


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixtures", default=os.path.join("tests", "fixtures"))
    parser.add_argument("--cli", default=os.path.join(
        "_build", "js", "debug", "build", "src", "cli", "cli.js"))
    parser.add_argument("--report", default=os.path.join("docs", "真实样本报告.md"))
    args = parser.parse_args()

    files = sorted(
        name
        for name in os.listdir(args.fixtures)
        if name.lower().endswith((".psd", ".psb"))
    )
    if not files:
        print("no fixtures; run python scripts/fetch_fixtures.py first")
        return 2

    rows = []
    failures = 0
    for index, name in enumerate(files, 1):
        path = os.path.join(args.fixtures, name)
        info, err = run_cli(args.cli, "info", path)
        status = {
            "name": name,
            "size": os.path.getsize(path),
            "info": info,
            "info_error": err,
        }
        if info is None:
            failures += 1
            rows.append(status)
            print(f"[{index}/{len(files)}] {name}: info failed: {err}")
            continue
        layers, layers_error = run_cli(args.cli, "layers", path)
        check, check_error = run_cli(args.cli, "check", path)
        roundtrip, roundtrip_error = run_cli(args.cli, "roundtrip", path)
        rewrite_problem = verify_rewrite(args.cli, path)
        status.update({
            "layers": layers,
            "layers_error": layers_error,
            "check": check,
            "check_error": check_error,
            "roundtrip": roundtrip,
            "roundtrip_error": roundtrip_error,
            "rewrite_problem": rewrite_problem,
        })
        problems = []
        if layers is None or "error" in layers:
            problems.append(f"layers: {layers_error or layers.get('error')}")
        if check is None or check.get("errors", 1) > 0:
            problems.append(f"check: {check_error or check.get('errors')} error(s)")
        if roundtrip is None or not roundtrip.get("ok", False):
            problems.append(f"roundtrip: {roundtrip_error or roundtrip}")
        if rewrite_problem:
            problems.append(f"rewrite: {rewrite_problem}")
        if problems:
            failures += 1
        status["problems"] = problems
        rows.append(status)
        print(f"[{index}/{len(files)}] {name}: " + ("OK" if not problems else "; ".join(problems)))

    reference = reference_fields(os.path.join(args.fixtures, files[0]))
    mismatch = 0
    if reference is not None:
        for row in rows:
            info = row.get("info")
            layers = row.get("layers")
            if not info or not layers:
                continue
            ref = reference_fields(os.path.join(args.fixtures, row["name"]))
            if ref is None or "error" in ref:
                continue
            row["reference"] = ref
            differences = compare_with_reference(info, layers, ref)
            row["reference_problems"] = differences
            if differences:
                mismatch += 1
                row.setdefault("problems", []).extend(
                    f"psd-tools: {item}" for item in differences
                )

    os.makedirs(os.path.dirname(args.report), exist_ok=True)
    with open(args.report, "w", encoding="utf-8") as handle:
        handle.write("# 真实样本回归报告\n\n")
        handle.write(f"- 语料：psd-tools 官方测试目录（{len(files)} 个 PSD / PSB）\n")
        handle.write("- 命令：`info --json` / `layers --json` / `check --json` / `roundtrip --json` / `rewrite --json`\n")
        handle.write(f"- 失败文件：{failures}\n")
        rewrite_failures = sum(1 for row in rows if row.get("rewrite_problem"))
        if reference is not None:
            handle.write(f"- 与 psd-tools 1.27.0 字段不一致：{mismatch}\n")
            handle.write(
                f"- 重写结果无法被 psd-tools 打开：{rewrite_failures}\n"
            )
        handle.write("\n| 文件 | 格式 | 画布 | 图层 | 结构校验 | 往返 |\n|---|---|---|---|---|---|\n")
        for row in rows:
            info = row.get("info") or {}
            if info:
                fmt = info.get("format", "-")
                canvas = f"{info.get('width')}×{info.get('height')}"
                leaves = row.get("layers", {}).get("layers", "-")
                check = row.get("check") or {}
                check_text = (
                    f"error {check.get('errors', '-')} / warning {check.get('warnings', '-')}"
                    if check else "失败"
                )
                rt = row.get("roundtrip") or {}
                rt_text = "一致" if rt.get("ok") else "失败"
            else:
                fmt = canvas = leaves = "-"
                check_text = rt_text = "解析失败"
            handle.write(
                f"| {row['name']} | {fmt} | {canvas} | {leaves} | {check_text} | {rt_text} |\n"
            )
        problems = [row for row in rows if row.get("problems")]
        if problems:
            handle.write("\n## 失败明细\n\n")
            for row in problems:
                handle.write(f"- `{row['name']}`：{'；'.join(row['problems'])}\n")
        handle.write("\n> 语料不随仓库分发，下载脚本见 `scripts/fetch_fixtures.py`。\n")

    print(f"\nreport: {args.report}")
    print(f"failures: {failures}, reference mismatches: {mismatch}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
