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
| probe-online | `a2ee947` | 11 | 13 | 1713.611742 | -87.465360 (-4.86%) |
| probe-budget | `3ffea5e` | 10 | 14 | 1772.628928 | -28.448174 (-1.58%) |
| adaptive-slice | `41da8b2` | 10 | 14 | 1751.669222 | -49.407880 (-2.74%) |
| learned-slice | `04a095c` | 11 | 13 | 1681.522194 | -119.554908 (-6.64%) |
| learned-global | `6c3b556` | 11 | 13 | 1683.698249 | -117.378853 (-6.52%) |
| learned-safe | `574c4f5` | 10 | 14 | 1745.921753 | -55.155349 (-3.06%) |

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

Run: `online-full_65e1f36_20260816T160758Z`

The run-local binary and manifest are frozen. Job 459336 covers manifest
indices 121--223. Job 459338 covers indices 1--120 after the original first
array was cancelled before producing results while correcting its concurrency
limit. Both jobs write to the same run directory and use the same binary,
timeout, seed, and `--fair_schedule online` configuration.

| Cases | Timeout | Solved | Unsolved | PAR-2 | Solved delta | PAR-2 delta |
|---:|---:|---:|---:|---:|---:|---:|
| 223 | 1000 s | 80 | 143 | 291157.016816 | -2 | +1406.087716 (+0.49%) |

The zero-initialized online model did not generalize from the development pilot:
it solved no baseline-unsolved cases and lost `cuads13.aig` and
`cutarb32ro.aig`. On the 80 cases solved by both runs it saved 1523.141487
seconds, but the two solved-to-timeout regressions outweighed that gain under
PAR-2. This version is therefore rejected as a final candidate.

The `probe-online` follow-up preserves the original random order and global
target for each skeleton's first round, then learns. It matched online's 11
pilot solves but had slightly worse pilot PAR-2. A targeted 1000-second check
did not recover `cutarb32ro` and did not solve seven sampled baseline-unsolved
cases. `probe-budget`, which gives the top-ranked post-probe task a 4x slice,
regressed to 10 pilot solves and is also not a final candidate.

The slice-learning variants preserve the original random task order and train
only the completion head. `learned-slice` gives a two-second initial slice to
states whose predicted one-second completion probability is below 0.65.
`learned-global` restricts boosts to global checks, and `learned-safe` further
requires a skeleton of at least four states. The unrestricted and global-only
versions improved the pilot most, but targeted long runs exposed regressions on
`cuads13.aig`. The guarded version restores original allocation on its
three-state skeleton, although repeated runs also showed substantial solver
path sensitivity. These versions remain useful experiment checkpoints rather
than final full-suite winners.

## Distance complement search

Runs: `distance-unsolved_1f129c7_20260816T165226Z` and
`distance-solved_41da8b2_20260816T172609Z`

The first run contains the 141 baseline-unsolved cases; the second contains the
82 baseline-solved cases. Their disjoint union is equivalent to a 223-case
distance evaluation and is checked by `compare_parts.py`.

| Cases | Solved | PAR-2 | Solved delta | PAR-2 delta |
|---:|---:|---:|---:|---:|
| 223 | 82 | 288784.104120 | 0 | -966.824980 (-0.33%) |

Distance newly solved `cuabq8fro.aig` in 671.764475 seconds and `cuffl11.aig`
in 435.839581 seconds. It lost `cuads13.aig` and `cutarb32ro.aig`, so it lowers
PAR-2 but does not yet satisfy the strict solved-count objective. A seed-2
search was stopped after 79 baseline-unsolved cases produced no complementary
solve.

## Bounded portfolio evaluation

Repeated scheduling experiments identified `cuads13.aig` as the decisive
regression. The single-CPU `fcbmc` tactic solves it in 12.67 CPU seconds, while
distance needs 435.84/671.76 seconds for its two complementary solves and
968.26 seconds for the slow retained `cutf1ro.aig`. This motivates a strict
20-second FCBMC probe followed by at most 980 seconds of distance FAIR.

Critical run: `fcbmc-distance-critical_4725dec_20260816T181528Z`

Full run: `fcbmc-distance-full_4725dec_20260816T181606Z`

| Cases | Solved | PAR-2 | Solved delta | PAR-2 delta |
|---:|---:|---:|---:|---:|
| 223 | 101 | 249789.469580 | +19 | -39961.459520 (-13.79%) |

Both phases use the exact run-local binary from the successful distance
complement search. The final run snapshots both binary copies, its runner,
manifest, source diff, metadata, and checksums; all three SHA-256 hashes are
`07f9d3b16b3744bf394a294fd8c702c47301d80ba2bec8a328ff5204f467499d`.

The portfolio newly solves 20 baseline-unsolved cases and loses only
`cutarb32ro.aig`, for a net gain of 19. The new cases are `6s307j00.aig`,
`arbi0s32bugp03.aig`, `arbixs16bugp03.aig`, `cuasq10.aig`, `cuasq11.aig`,
`cucab10.aig`, `cuffl12.aig`, and 13 members of the `lmcs06dme*` family. On
the 81 cases solved by both runs it also saves 1131.615345 aggregate seconds.
The critical run confirms `cuads13.aig` result 1 in 12.709607 seconds and
retains the slow `cutf1ro.aig` in 974.584631 seconds. A 15-second sensitivity
run did not reproduce the fast `cuads13` exit, validating the larger probe
margin.

This is the first configuration that satisfies both strict objectives. Its
large gain comes from a bounded algorithm portfolio, not from the learned FAIR
schedule. To test the original ML hypothesis under the safer front end, a
second full run uses the same 20-second FCBMC probe followed by the scalar C++
`learned-global` online scheduler:

ML-inclusive run: `fcbmc-learned-global-full_4725dec_20260816T184318Z`

| Cases | Solved | PAR-2 | Solved delta | PAR-2 delta |
|---:|---:|---:|---:|---:|
| 223 | 102 | 247933.455805 | +20 | -41817.473295 (-14.43%) |

This was the best result before the final fallback ablations below. It newly
solves 21 baseline-unsolved cases, loses only `cutarb32ro.aig`, and saves
1921.110595 aggregate seconds on the 81 cases solved by both it and the
baseline. Relative to the otherwise identical bounded portfolio with the
distance fallback, the online learner adds one solve, `cuabq8fro.aig` in
935.458346 seconds, loses none, lowers PAR-2 by 1856.013775 (-0.74%), and saves
791.472121 seconds across their 101 common solves.

## Full fallback ablations

Runs:

* `learned-global-only-full_3add13c_20260817T013100Z`
* `fcbmc-baseline-full_3add13c_20260817T014054Z`

| Configuration | Cases | Solved | PAR-2 | Solved delta | PAR-2 delta |
|---|---:|---:|---:|---:|---:|
| learned-global only, 1000 s | 223 | 81 | 290228.139080 | -1 | +477.209980 (+0.16%) |
| FCBMC 20 s + baseline FAIR remainder | 223 | 103 | 246568.010879 | +21 | -43182.918221 (-14.90%) |

The online scheduler alone newly solves `cuabq8fro.aig` in 466.175481 seconds,
but loses `cuads13.aig` and `cutarb32ro.aig`. It saves 918.194705 seconds on
the 80 cases solved by both it and the baseline, yet the two solved-to-timeout
regressions dominate PAR-2. It therefore does not beat baseline in isolation.

The FCBMC-plus-baseline portfolio is the best measured full result. It retains
all 82 baseline solves, adds 21, and saves 1584.647199 seconds across those 82
common solves. Relative to FCBMC plus learned-global, it gains `cuffl11.aig`
and restores `cutarb32ro.aig`, loses `cuabq8fro.aig`, and therefore has one
more net solve and 1365.444926 lower PAR-2. Its 101 common solves are actually
505.890794 seconds slower, so the score improvement comes from solved-set
complementarity rather than broad runtime savings.

These ablations show that the 20-second FCBMC front end is responsible for most
of the absolute improvement. The learned fallback is better than the distance
fallback in this experiment, but not better than the original FAIR fallback.
An initially submitted pure-FCBMC run was cancelled after the intended
FCBMC-plus-baseline definition was clarified; its partial results are excluded.
