# FAIR scheduling experiment log

All reported scores use the harness contract in `README.md`: fixed seed 1,
single CPU, result 0/1 solved, and PAR-2 with the stated per-case timeout.

## Full original FAIR baseline

Run: `baseline_e1a209f_20260816T152745Z`

| Cases | Timeout | Solved | Result 0 | Result 1 | Unsolved | PAR-2 |
|---:|---:|---:|---:|---:|---:|---:|
| 223 | 1000 s | 82 | 46 | 36 | 141 | 289750.929100 |

This is the one and only full baseline run. Its binary was snapshotted before
any scheduling instrumentation was compiled. The first 80 cases completed
normally. A subsequently edited shared runner exposed an empty-array expansion
incompatibility on the compute-node Bash; affected zero-CPU elements were
resubmitted against the same run-local binary and manifest. The run finished
with 223 result files, no missing cases, 82 exit code 0, and 141 GNU `timeout`
exit code 124.

## 24-case, 60-second development pilot

The pilot contains 12 evenly spaced baseline-unsolved cases and 12 quantiles of
baseline-solved runtime. It is a development set, not an independent test set;
the full 223-case comparison is decisive.

| Schedule | Commit | Solved | Unsolved | PAR-2 | Change vs random |
|---|---|---:|---:|---:|---:|
| random | `f4c6853` | 10 | 14 | 1801.077102 | reference |
| distance | `026e0a7` | 10 | 14 | 1775.189700 | -25.887402 (-1.44%) |
| online | `65e1f36` | 11 | 13 | 1703.648499 | -97.428603 (-5.41%) |

The distance heuristic runs global reachability first, sorts cycle checks by
Hamming distance and target positive-literal count, and chooses the global
target with the fewest positive literals. It exchanged one solved case for
another relative to random.

The online schedule keeps that ordering for its first eight observations, then
uses two 12-feature logistic models trained by immediate SGD updates. One head
predicts completion within the current time slice and the other predicts a
proof; tasks are ranked by `P(completion) + 2 * P(proof)`. Features describe
task kind, skeleton/fairness position, cube size and polarity, Hamming distance,
time slice, round, and incremental IC3 state. It uses only scalar C++ math and
has no external ML runtime.

## Full online evaluation

Run: `online-full_65e1f36_20260816T160758Z` (in progress)

The run-local binary and manifest are frozen. Job 459336 covers manifest
indices 121--223. Job 459338 covers indices 1--120 after the original first
array was cancelled before producing results while correcting its concurrency
limit. Both jobs write to the same run directory and use the same binary,
timeout, seed, and `--fair_schedule online` configuration.
