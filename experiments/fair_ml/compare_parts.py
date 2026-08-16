#!/usr/bin/env python3
"""Compare a complete baseline with a candidate split across run directories."""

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


def read_part(raw_path):
    run_dir = Path(raw_path).resolve()
    metadata = read_metadata(run_dir)
    timeout = float(metadata["timeout_seconds"])
    expected = int(metadata["case_count"])
    cases = {}
    for result_path in sorted((run_dir / "results").glob("*.tsv")):
        fields = result_path.read_text().rstrip("\n").split("\t")
        if len(fields) != 7:
            raise ValueError("malformed result: {}".format(result_path))
        index, benchmark, result, solved, exit_code, wall_seconds, path = fields
        wall = float(wall_seconds)
        is_solved = solved == "1" and result in {"0", "1"}
        if benchmark in cases:
            raise ValueError("duplicate benchmark in {}: {}".format(
                run_dir, benchmark))
        cases[benchmark] = {
            "index": int(index),
            "benchmark": benchmark,
            "result": int(result),
            "solved": is_solved,
            "exit_code": int(exit_code),
            "wall_seconds": wall,
            "par2": min(wall, timeout) if is_solved else 2.0 * timeout,
            "path": path,
        }
    if len(cases) != expected:
        raise ValueError("run is incomplete: {} has {}/{} results".format(
            run_dir, len(cases), expected))
    return run_dir, timeout, cases


def compact(case):
    return {
        "benchmark": case["benchmark"],
        "result": case["result"],
        "wall_seconds": case["wall_seconds"],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("baseline")
    parser.add_argument("candidate_parts", nargs="+")
    args = parser.parse_args()

    base_dir, timeout, baseline = read_part(args.baseline)
    candidate = {}
    part_dirs = []
    for raw_part in args.candidate_parts:
        part_dir, part_timeout, cases = read_part(raw_part)
        if part_timeout != timeout:
            parser.error("runs use different timeouts")
        overlap = set(candidate).intersection(cases)
        if overlap:
            parser.error("candidate parts overlap at {}".format(
                sorted(overlap)[0]))
        candidate.update(cases)
        part_dirs.append(str(part_dir))

    missing = set(baseline).difference(candidate)
    extra = set(candidate).difference(baseline)
    if missing or extra:
        parser.error("candidate union differs from baseline "
                     "(missing={}, extra={})".format(len(missing), len(extra)))

    gains = []
    losses = []
    common = []
    for benchmark in sorted(baseline):
        base = baseline[benchmark]
        cand = candidate[benchmark]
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
        "candidate_parts": part_dirs,
        "cases": len(baseline),
        "timeout_seconds": timeout,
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
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
