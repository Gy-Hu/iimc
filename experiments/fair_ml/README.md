# FAIR online resource-allocation experiments

This directory contains reproducible experiments for the hypothesis that FAIR's
reachability checks should receive resources according to their observed value,
rather than a fresh random order for every skeleton.

The first checkpoint is intentionally model-free: it freezes the original FAIR
implementation and measures it once on all HWMCC 2017 liveness cases. Later
commits add observability, deterministic heuristics, and finally a small online
CPU-only learner. Every experiment uses the same manifest and scoring code.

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
job ID.

After the array has finished:

```bash
python3 experiments/fair_ml/summarize.py \
  experiments/fair_ml/runs/<run-directory>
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
