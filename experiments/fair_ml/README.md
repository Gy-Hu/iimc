# FAIR online resource-allocation experiments

This directory contains reproducible experiments for the hypothesis that FAIR's
reachability checks should receive resources according to their observed value,
rather than a fresh random order for every skeleton.

The first checkpoint is intentionally model-free: it freezes the original FAIR
implementation and measures it once on all HWMCC 2017 liveness cases. Later
commits add observability, deterministic heuristics, and finally a small online
CPU-only learner. Every experiment uses the same manifest and scoring code.

## Recorded outputs

* `RESULTS.md` records the completed pilot and full-suite scores.
* `EXPERIMENTS.xlsx` contains the 223-case result matrix, per-case changes,
  long-form raw rows, run summaries, and run provenance.
* `LESSONS_LEARNED.md` is the postmortem for rejected ideas, invalid or
  incomplete runs, harness failures, and the recommended restart protocol.

## Metric contract

* Per-case FAIR budget: 1000 seconds.
* Result `0` or `1`: solved; result `2`, timeout, crash, or missing result: unsolved.
* PAR-2: solved wall time (capped at 1000 seconds), otherwise 2000 seconds.
* A fixed IImc random seed is recorded for repeatability.
* GNU `timeout` enforces the exact wall-time budget; LSF only provides cleanup
  headroom if the wrapper itself becomes stuck.

## Baseline

From the repository root:

```bash
experiments/fair_ml/prepare_benchmarks.sh
experiments/fair_ml/submit_baseline.sh
```

The submitter snapshots the current `iimc` binary and Git diff into a timestamped
directory under `experiments/fair_ml/runs/`, then submits one LSF array element
per benchmark to the `bmcpu` queue. Arrays are split into groups of 120 to stay
below the cluster's 150-element array limit. Set `ARRAY_CHUNK` to a value from
1 to 150 to override this. The script prints the run directory and every LSF
job ID. Before submitting each chunk it also waits until the current number of
pending elements plus the new chunk is at most 145; override this safety margin
with `PENDING_CEILING` only if the cluster policy changes.

After the array has finished:

```bash
python3 experiments/fair_ml/summarize.py \
  experiments/fair_ml/runs/<run-directory>
```

Compare two complete runs with identical manifests and timeouts using:

```bash
python3 experiments/fair_ml/compare_runs.py \
  experiments/fair_ml/runs/<baseline> \
  experiments/fair_ml/runs/<candidate>
```

The comparison reports solved/PAR-2 deltas, newly solved and lost cases, and
the aggregate runtime delta on cases solved by both runs.

If a candidate was evaluated as disjoint solved/unsolved subsets, compare the
union without renumbering assumptions using:

```bash
python3 experiments/fair_ml/compare_parts.py \
  experiments/fair_ml/runs/<baseline> \
  experiments/fair_ml/runs/<candidate-part-1> \
  experiments/fair_ml/runs/<candidate-part-2>
```

Useful LSF commands:

```bash
bjobs -w
bjobs -l <job-id>
bpeek '<job-id>[<index>]'
bkill <job-id>
```

Do not rebuild or overwrite the run-local binary after submission. The source
tree may evolve while an earlier experiment remains in flight.

## Scheduling observations

An instrumented build can write one attempt-level TSV with
`--fair_stats <path>`. Aggregate one or more files with:

```bash
python3 experiments/fair_ml/analyze_attempts.py <stats-file-or-directory> ...
```

The report groups completion rates by task kind, time slice, round, skeleton
size, literal polarity, Hamming distance, and whether incremental IC3 state was
already available. These correlations guide the next scheduling heuristic;
they are not treated as causal effects.

For an instrumented pilot or a later scheduling variant, select a manifest and
pass any additional IImc options after the submitter name:

```bash
RUN_LABEL=stats-pilot MANIFEST=/path/to/pilot.manifest TIMEOUT_SECONDS=60 \
  experiments/fair_ml/submit_variant.sh
```

`FAIR_STATS=1` is the default for variants; set it to `0` for timing-only full
evaluations. As with the baseline, the binary, manifest, source diff, metadata,
and checksums are frozen under the run directory before submission. Additional
IImc options, when needed, may be placed after `submit_variant.sh`.

## Bounded portfolios

`run_portfolio_case.sh` executes two fresh, sequential single-CPU phases under
one exact wall-clock budget. The submitter snapshots the runner and both
binaries, so source-tree changes cannot affect a live run. For example, this
allocates 20 seconds to fair-cycle BMC and the remainder to FAIR's distance
schedule:

```bash
RUNNER="$PWD/experiments/fair_ml/run_portfolio_case.sh" \
PORTFOLIO_FIRST_SECONDS=20 \
PORTFOLIO_FIRST_SCHEDULE=fcbmc \
PORTFOLIO_SECOND_SCHEDULE=distance \
IIMC_BIN=/path/to/first/iimc \
SECOND_IIMC_BIN=/path/to/second/iimc \
FAIR_STATS=0 TIMEOUT_SECONDS=1000 \
experiments/fair_ml/submit_variant.sh
```

Supported phase names are `baseline` (for the pre-option baseline binary),
`fcbmc`, `random`, `distance`, `learned-global`, `learned-safe`, and
`learned-distance`. The second phase receives only the measured remaining
wall time, not a fresh full timeout.
