#!/usr/bin/env python3
"""Select solved or unsolved cases from a completed run into a manifest."""

import argparse
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("run_dir")
    parser.add_argument("output")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--solved", action="store_true")
    group.add_argument("--unsolved", action="store_true")
    args = parser.parse_args()

    run_dir = Path(args.run_dir).resolve()
    selected = []
    for result_path in sorted((run_dir / "results").glob("*.tsv")):
        fields = result_path.read_text().rstrip("\n").split("\t")
        if len(fields) != 7:
            raise ValueError(f"malformed result: {result_path}")
        index, benchmark, result, solved, exit_code, wall_seconds, path = fields
        is_solved = solved == "1" and result in {"0", "1"}
        if is_solved == args.solved:
            selected.append((int(index), path))

    selected.sort()
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("".join(path + "\n" for _, path in selected))
    print(f"selected={len(selected)} output={output}")


if __name__ == "__main__":
    main()
