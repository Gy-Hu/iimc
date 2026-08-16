#!/usr/bin/env python3
"""Summarize FAIR per-attempt scheduling observations."""

import argparse
import csv
from collections import defaultdict
from pathlib import Path


class Summary:
    def __init__(self):
        self.attempts = 0
        self.resolved = 0
        self.proofs = 0
        self.reachable = 0
        self.timeouts = 0
        self.cpu_seconds = 0.0

    def add(self, row):
        outcome = row["outcome"]
        self.attempts += 1
        self.resolved += outcome != "timeout"
        self.proofs += outcome == "proof"
        self.reachable += outcome == "reachable"
        self.timeouts += outcome == "timeout"
        self.cpu_seconds += float(row["cpu_seconds"])


def ratio_bucket(numerator, denominator):
    if numerator < 0 or denominator <= 0:
        return "n/a"
    ratio = numerator / denominator
    if ratio == 0:
        return "0"
    if ratio <= 0.25:
        return "(0,.25]"
    if ratio <= 0.5:
        return "(.25,.5]"
    if ratio <= 0.75:
        return "(.5,.75]"
    return "(.75,1]"


def size_bucket(value):
    if value == 1:
        return "1"
    if value <= 3:
        return "2-3"
    if value <= 7:
        return "4-7"
    return "8+"


def round_bucket(value):
    return str(value) if value <= 2 else "3+"


def discover(paths):
    files = []
    for raw in paths:
        path = Path(raw)
        if path.is_dir():
            files.extend(sorted(path.rglob("*.tsv")))
        elif path.is_file():
            files.append(path)
    return files


def print_group(title, summaries):
    print("\n" + title)
    print("value\tattempts\tresolved\tresolved_pct\tproofs\treachable\ttimeouts\tavg_cpu_s")
    for key in sorted(summaries, key=str):
        summary = summaries[key]
        resolved_pct = 100.0 * summary.resolved / summary.attempts
        avg_cpu = summary.cpu_seconds / summary.attempts
        print(
            f"{key}\t{summary.attempts}\t{summary.resolved}\t{resolved_pct:.2f}"
            f"\t{summary.proofs}\t{summary.reachable}\t{summary.timeouts}\t{avg_cpu:.6f}"
        )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("paths", nargs="+", help="stats TSV files or directories")
    args = parser.parse_args()

    files = discover(args.paths)
    if not files:
        parser.error("no stats TSV files found")

    groups = {
        name: defaultdict(Summary)
        for name in (
            "kind",
            "timeout_seconds",
            "round",
            "skeleton_size",
            "target_positive_ratio",
            "hamming_ratio",
            "incremental_state",
        )
    }
    total = Summary()
    rows = 0
    for path in files:
        with path.open(newline="") as stream:
            reader = csv.DictReader(stream, delimiter="\t")
            for row in reader:
                rows += 1
                total.add(row)
                literals = int(row["literals"])
                hamming = int(row["hamming"])
                target_positive = int(row["target_positive"])
                incr_before = int(row["incr_before"])
                keys = {
                    "kind": row["kind"],
                    "timeout_seconds": row["timeout_seconds"],
                    "round": round_bucket(int(row["round"])),
                    "skeleton_size": size_bucket(int(row["skeleton_size"])),
                    "target_positive_ratio": ratio_bucket(target_positive, literals),
                    "hamming_ratio": ratio_bucket(hamming, literals),
                    "incremental_state": "reused" if incr_before else "fresh",
                }
                for name, key in keys.items():
                    groups[name][key].add(row)

    print(f"files\t{len(files)}")
    print(f"attempts\t{rows}")
    print(f"resolved\t{total.resolved}")
    print(f"resolved_pct\t{100.0 * total.resolved / total.attempts:.2f}")
    print(f"proofs\t{total.proofs}")
    print(f"reachable\t{total.reachable}")
    print(f"timeouts\t{total.timeouts}")
    for name, summaries in groups.items():
        print_group(name, summaries)


if __name__ == "__main__":
    main()
