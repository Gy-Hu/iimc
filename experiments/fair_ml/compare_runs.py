#!/usr/bin/env python3
"""Compare two complete FAIR experiment runs by manifest index."""

import argparse
import json
from pathlib import Path


def read_metadata(run_dir):
    metadata = {}
    for line in (run_dir / "metadata.txt").read_text().splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            metadata[key] = value
    return metadata


def read_run(raw_path):
    run_dir = Path(raw_path).resolve()
    metadata = read_metadata(run_dir)
    timeout = float(metadata["timeout_seconds"])
    expected = int(metadata["case_count"])
    cases = {}
    for result_path in sorted((run_dir / "results").glob("*.tsv")):
        fields = result_path.read_text().rstrip("\n").split("\t")
        if len(fields) != 7:
            raise ValueError(f"malformed result: {result_path}")
        index, benchmark, result, solved, exit_code, wall_seconds, path = fields
        index = int(index)
        wall = float(wall_seconds)
        is_solved = solved == "1" and result in {"0", "1"}
        cases[index] = {
            "index": index,
            "benchmark": benchmark,
            "result": int(result),
            "solved": is_solved,
            "exit_code": int(exit_code),
            "wall_seconds": wall,
            "par2": min(wall, timeout) if is_solved else 2.0 * timeout,
            "path": path,
        }
    if len(cases) != expected:
        raise ValueError(
            f"run is incomplete: {run_dir} has {len(cases)}/{expected} results"
        )
    return run_dir, timeout, expected, cases


def compact(case):
    return {
        "index": case["index"],
        "benchmark": case["benchmark"],
        "result": case["result"],
        "wall_seconds": case["wall_seconds"],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    args = parser.parse_args()

    base_dir, base_timeout, base_expected, baseline = read_run(args.baseline)
    cand_dir, cand_timeout, cand_expected, candidate = read_run(args.candidate)
    if base_timeout != cand_timeout:
        parser.error("runs use different timeouts")
    if base_expected != cand_expected or set(baseline) != set(candidate):
        parser.error("runs do not contain the same manifest indices")

    gains = []
    losses = []
    common = []
    for index in sorted(baseline):
        base = baseline[index]
        cand = candidate[index]
        if cand["benchmark"] != base["benchmark"]:
            parser.error(f"benchmark mismatch at manifest index {index}")
        if cand["solved"] and not base["solved"]:
            gains.append(compact(cand))
        elif base["solved"] and not cand["solved"]:
            losses.append(compact(base))
        elif base["solved"] and cand["solved"]:
            common.append((base, cand))

    base_solved = sum(case["solved"] for case in baseline.values())
    cand_solved = sum(case["solved"] for case in candidate.values())
    base_par2 = sum(case["par2"] for case in baseline.values())
    cand_par2 = sum(case["par2"] for case in candidate.values())
    base_common_time = sum(pair[0]["wall_seconds"] for pair in common)
    cand_common_time = sum(pair[1]["wall_seconds"] for pair in common)
    summary = {
        "baseline_run": str(base_dir),
        "candidate_run": str(cand_dir),
        "cases": base_expected,
        "timeout_seconds": base_timeout,
        "baseline_solved": base_solved,
        "candidate_solved": cand_solved,
        "solved_delta": cand_solved - base_solved,
        "baseline_par2": base_par2,
        "candidate_par2": cand_par2,
        "par2_delta": cand_par2 - base_par2,
        "par2_change_percent": 100.0 * (cand_par2 - base_par2) / base_par2,
        "newly_solved": gains,
        "lost_solved": losses,
        "common_solved_cases": len(common),
        "baseline_common_solved_time": base_common_time,
        "candidate_common_solved_time": cand_common_time,
        "common_solved_time_delta": cand_common_time - base_common_time,
    }
    output = json.dumps(summary, indent=2) + "\n"
    (cand_dir / "comparison.json").write_text(output)
    print(output, end="")


if __name__ == "__main__":
    main()
