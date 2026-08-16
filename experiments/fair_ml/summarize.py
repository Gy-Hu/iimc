#!/usr/bin/env python3
import csv
import json
import pathlib
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} RUN_DIR", file=sys.stderr)
        return 2

    run_dir = pathlib.Path(sys.argv[1]).resolve()
    metadata = {}
    for line in (run_dir / "metadata.txt").read_text().splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            metadata[key] = value

    timeout = float(metadata["timeout_seconds"])
    expected = int(metadata["case_count"])
    rows = []
    for result_path in sorted((run_dir / "results").glob("*.tsv")):
        fields = result_path.read_text().rstrip("\n").split("\t")
        if len(fields) != 7:
            raise ValueError(f"malformed result: {result_path}")
        index, benchmark, result, solved, exit_code, wall_seconds, path = fields
        wall = float(wall_seconds)
        is_solved = solved == "1" and result in {"0", "1"}
        par2 = min(wall, timeout) if is_solved else 2.0 * timeout
        rows.append({
            "index": int(index),
            "benchmark": benchmark,
            "result": int(result),
            "solved": int(is_solved),
            "exit_code": int(exit_code),
            "wall_seconds": wall,
            "par2": par2,
            "path": path,
        })

    rows.sort(key=lambda row: row["index"])
    solved = sum(row["solved"] for row in rows)
    summary = {
        "run_dir": str(run_dir),
        "expected_cases": expected,
        "completed_cases": len(rows),
        "missing_cases": expected - len(rows),
        "solved_cases": solved,
        "unsolved_completed_cases": len(rows) - solved,
        "par2": sum(row["par2"] for row in rows)
                + max(0, expected - len(rows)) * 2.0 * timeout,
        "timeout_seconds": timeout,
    }

    with (run_dir / "cases.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys() if rows else [
            "index", "benchmark", "result", "solved", "exit_code",
            "wall_seconds", "par2", "path",
        ])
        writer.writeheader()
        writer.writerows(rows)
    (run_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
