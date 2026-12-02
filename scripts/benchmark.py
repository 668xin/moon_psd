"""Benchmark moon_psd against psd-tools 1.27.0 on real samples.

Usage:
    python scripts/benchmark.py [--iterations 5]

Writes docs/性能基准.md. Both sides run in-process; Node startup and Python
interpreter startup are excluded from the measured loop.
"""

import argparse
import io
import json
import os
import subprocess
import time


def ours(cli, path, iterations):
    proc = subprocess.run(
        ["node", cli, "bench", path, str(iterations), "--json"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.strip() or f"exit {proc.returncode}")
    return json.loads(proc.stdout.strip().splitlines()[-1])


def theirs(path, iterations):
    from psd_tools import PSDImage

    parse_total = 0.0
    write_total = 0.0
    for _ in range(iterations):
        start = time.perf_counter()
        psd = PSDImage.open(path)
        _ = list(psd.descendants())
        parse_total += time.perf_counter() - start

        start = time.perf_counter()
        buffer = io.BytesIO()
        psd.save(buffer)
        write_total += time.perf_counter() - start
    return parse_total * 1000 / iterations, write_total * 1000 / iterations


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--iterations", type=int, default=5)
    parser.add_argument("--fixtures", default=os.path.join("tests", "fixtures"))
    parser.add_argument("--cli", default=os.path.join(
        "_build", "js", "debug", "build", "src", "cli", "cli.js"))
    parser.add_argument("--report", default=os.path.join("docs", "性能基准.md"))
    args = parser.parse_args()

    samples = [
        "1layer.psd",
        "adjustment-mask.psd",
        "group.psb",
        "masks.psd",
        "cmyk-alpha-spot.psd",
        "32bit.psd",
        "32bit5x5.psd",
    ]
    rows = []
    for name in samples:
        path = os.path.join(args.fixtures, name)
        if not os.path.exists(path):
            continue
        data = ours(args.cli, path, args.iterations)
        try:
            ref_parse, ref_write = theirs(path, args.iterations)
        except Exception as error:  # noqa: BLE001
            print(f"{name}: psd-tools failed: {error}")
            ref_parse = ref_write = None
        rows.append({
            "name": name,
            "size": data["bytes"],
            "layers": data["layers"],
            "parse": data["parse_ms"],
            "write": data["write_ms"],
            "ref_parse": ref_parse,
            "ref_write": ref_write,
        })
        print(f"{name}: ours {data['parse_ms']:.2f}/{data['write_ms']:.2f} ms, "
              f"psd-tools {ref_parse and round(ref_parse, 2)}/{ref_write and round(ref_write, 2)} ms")

    def ratio(value, ref):
        if value is None or not ref:
            return "-"
        return f"{value / ref:.2f}×"

    os.makedirs(os.path.dirname(args.report), exist_ok=True)
    with open(args.report, "w", encoding="utf-8") as handle:
        handle.write("# 性能基准\n\n")
        handle.write(f"- 迭代：{args.iterations} 次取平均，计时循环内不含进程启动\n")
        handle.write("- moon_psd：Node.js 运行时，`cli.js bench`（解析 + 重写 Layer and Mask）\n")
        handle.write("- 参照：CPython 3.13 + psd-tools 1.27.0（`PSDImage.open` + `save`）\n")
        handle.write("- 两者运行时不同，只用于量级对照，不代表语言性能\n\n")
        handle.write("| 样本 | 大小 | 图层 | moon_psd 解析 | psd-tools 解析 | 解析比 | moon_psd 重写 | psd-tools 写盘 | 写盘比 |\n")
        handle.write("|---|---|---|---|---|---|---|---|---|\n")
        for row in rows:
            handle.write(
                f"| {row['name']} | {row['size']} B | {row['layers']} | "
                f"{row['parse']:.2f} ms | {row['ref_parse'] or 0:.2f} ms | "
                f"{ratio(row['parse'], row['ref_parse'])} | "
                f"{row['write']:.2f} ms | {row['ref_write'] or 0:.2f} ms | "
                f"{ratio(row['write'], row['ref_write'])} |\n"
            )
        handle.write("\n> 样本不随仓库分发；先运行 `python scripts/fetch_fixtures.py`。\n")
    print(f"report: {args.report}")


if __name__ == "__main__":
    main()
