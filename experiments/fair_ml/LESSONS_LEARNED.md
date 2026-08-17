# FAIR scheduling experiment postmortem

This note records negative results, invalid or incomplete runs, and operational
mistakes from `exp/fair-online-learning`. It is intended to prevent a fresh
branch from repeating the same search path. Positive headline results remain in
`RESULTS.md`; per-case evidence is in `EXPERIMENTS.xlsx`.

## Executive conclusion

The original hypothesis was that a small online learner could allocate FAIR
reachability work better than the original randomized schedule. The experiments
did not support that hypothesis on the full 223-case HWMCC 2017 liveness suite.

The large improvement came from algorithmic complementarity: a bounded
20-second FCBMC front end followed by FAIR. The strongest measured fallback was
the original baseline FAIR schedule, not a learned schedule:

| Full configuration | Solved | PAR-2 | Solved delta | PAR-2 delta |
|---|---:|---:|---:|---:|
| baseline FAIR | 82 | 289750.929100 | 0 | 0 |
| learned-global only, 1000 s | 81 | 290228.139080 | -1 | +477.209980 |
| FCBMC 20 s + distance FAIR 980 s | 101 | 249789.469580 | +19 | -39961.459520 |
| FCBMC 20 s + learned-global FAIR 980 s | 102 | 247933.455805 | +20 | -41817.473295 |
| FCBMC 20 s + baseline FAIR 980 s | 103 | 246568.010879 | +21 | -43182.918221 |

Do not describe the final gain as an ML win. Most of it is attributable to the
FCBMC front end; the learned fallback is weaker than the baseline fallback.

## Rejected scheduling ideas

### 1. Zero-initialized online ranking overfit the development pilot

The two-head online logistic scheduler looked promising on the 24-case,
60-second development pilot: 11 solved versus random's 10, with PAR-2 reduced
from 1801.077102 to 1703.648499. That result did not generalize.

The full run `online-full_65e1f36_20260816T160758Z` solved 80 cases, two fewer
than baseline, and increased PAR-2 by 1406.087716. It solved no
baseline-unsolved case and lost `cuads13.aig` and `cutarb32ro.aig`. Although it
saved 1523.141487 seconds over the 80 commonly solved cases, two new timeouts
dominated PAR-2.

Lesson: a small, deliberately balanced pilot is useful for rapid rejection but
is not an acceptance test. Online decisions made from a zero-initialized model
can disrupt rare long-running proofs before the model has useful observations.

### 2. An initial probe round did not remove the regression

`probe-online` preserved the original random order and global target during the
first round, then enabled learning. It still solved 11/24 pilot cases with
slightly worse PAR-2 than the original online variant. A targeted 1000-second
check did not recover `cutarb32ro.aig` and did not solve seven sampled
baseline-unsolved cases.

Lesson: preserving one round is not enough evidence that later learned
reordering is safe. A regression set must include the slow baseline solves, not
only short pilot cases.

### 3. Giving the top learned task a larger slice regressed

`probe-budget` assigned a 4x slice to the top-ranked task after probing. It fell
back to 10/24 pilot solves and PAR-2 1772.628928.

Lesson: predicted priority and deserved CPU budget are different questions. A
ranking error becomes more expensive when it is coupled to a larger slice.

### 4. Learned slice variants did not establish a robust full-suite gain

The slice variants retained random task order and changed only initial budgets:

| Variant | Pilot solved | Pilot PAR-2 | Failure signal |
|---|---:|---:|---|
| adaptive-slice | 10 | 1751.669222 | no solved-count gain |
| learned-slice | 11 | 1681.522194 | targeted long-run regression on `cuads13.aig` |
| learned-global | 11 | 1683.698249 | targeted long-run regression; full learned-only run lost two baseline solves |
| learned-safe | 10 | 1745.921753 | restored a guarded case but lost the pilot solved-count gain |

The decisive learned-only ablation
`learned-global-only-full_3add13c_20260817T013100Z` solved 81 cases and had
PAR-2 290228.139080. It newly solved `cuabq8fro.aig`, but lost `cuads13.aig`
and `cutarb32ro.aig`.

Lesson: a learned schedule that exchanges multiple established solves for one
new solve is not a robust improvement. Report solved-set changes, not only
aggregate time on common solves.

### 5. Distance ordering improved PAR-2 but failed the solved-count objective

The logical union of
`distance-unsolved_1f129c7_20260816T165226Z` and
`distance-solved_41da8b2_20260816T172609Z` solved the same 82 cases as baseline
and reduced PAR-2 by 966.824980. It newly solved `cuabq8fro.aig` and
`cuffl11.aig`, but lost `cuads13.aig` and `cutarb32ro.aig`.

A seed-2 complement search was stopped after 79 baseline-unsolved cases yielded
no additional solve.

Lesson: a lower PAR-2 can hide solved-set churn. If the objective requires a
strict solved-count increase, evaluate new and lost cases explicitly before
promoting a heuristic.

### 6. A 15-second FCBMC probe was not robust enough

The 20-second FCBMC critical run solved `cuads13.aig` in 12.709607 seconds. A
15-second sensitivity run did not reproduce that solve and solved only 1/4
critical cases, versus 2/4 with the 20-second probe.

Lesson: do not set a phase budget directly at one observed runtime. Allow a
margin for solver-path and host variability, then validate on a critical set.

### 7. Learned fallback remained inferior after adding the successful front end

FCBMC 20 s plus learned-global FAIR solved 102 cases with PAR-2 247933.455805.
The otherwise comparable FCBMC plus baseline FAIR run solved 103 and reduced
PAR-2 by another 1365.444926. The learned fallback gained `cuabq8fro.aig`, but
the baseline fallback gained `cuffl11.aig` and retained `cutarb32ro.aig`.

Lesson: a strong front end can mask a weak fallback. Always ablate the fallback
against the unmodified baseline under the same front-end budget.

## Invalid, cancelled, or incomplete runs

These directories are provenance, not scientific results:

| Run | State | How to treat it |
|---|---|---|
| `fcbmc-only-full_3add13c_20260817T013031Z` | cancelled after 50/223 results | exclude; it implemented pure FCBMC, not the requested FCBMC-plus-baseline ablation |
| `online-full_65e1f36_20260816T160909Z` | zero results | duplicate/corrected submission; exclude |
| `safe-portfolio-full_574c4f5_20260816T175733Z` | zero results | cancelled exploratory submission; exclude |
| `dual-portfolio-full_1649846_20260816T180617Z` | zero results | cancelled exploratory submission; exclude |
| `portfolio-critical_55c44da_20260816T174626Z` and related safe/learned/dual/reverse critical directories | zero results | setup or cancelled probes; do not infer algorithm performance |

The phrase **FCBMC-only** was ambiguous during this work. The requested
ablation means **FCBMC for 20 seconds, then baseline FAIR for the remaining
budget**. A 1000-second pure-FCBMC run is a different configuration and must be
named `pure-FCBMC` if tested later.

Lesson: write the phase sequence and exact budget into the configuration name
before submission. Never summarize a partial run as if missing cases were
ordinary timeouts unless that scoring treatment was predeclared.

## Harness and cluster failures

### Freeze the runner as well as the binary

During the baseline, a shared runner edit exposed an empty-array expansion
incompatibility with the compute-node Bash. Some zero-CPU array elements had to
be resubmitted using the same frozen binary and manifest.

The run-local artifact must include the executable, runner, manifest, metadata,
source diff, command line, and checksums. Do not let a live job reference a
runner or binary that can be rebuilt in the source tree.

### Test wrappers on a compute node

Login-shell behavior is not sufficient validation. Before a large array,
submit a one-case smoke job that exercises empty optional-argument lists,
timeouts, result parsing, and output paths under the actual compute-node shell.

### Respect LSF array and pending limits

The cluster limits arrays to 150 elements. Use chunks no larger than 120 and
keep pending elements below the documented safety ceiling. The first online
array was cancelled before producing results while its concurrency was being
corrected; later chunks wrote to the same frozen run directory.

### Zero-result directories are not negative evidence

A directory name alone does not prove that an experiment ran. Require the
expected number of result TSV files, run `summarize.py`, verify zero missing
cases, and compare benchmark-name sets before interpreting a score.

### Solver path sensitivity is material

Repeated executions showed meaningful runtime and solved-status variation for
critical cases. Preserve exact binaries and seeds, but do not assume they remove
all host- and path-dependent variation. Recheck any conclusion that depends on
a single case close to the timeout or phase boundary.

## Recommended restart protocol

1. Keep the original frozen baseline and its 223-case per-case table as the
   reference unless the compiler, machine class, or benchmark set changes.
2. Give every configuration an unambiguous phase name, for example
   `fcbmc20-baseline980`, and record the complete command before submission.
3. Run one compute-node smoke case before any array submission.
4. Maintain a critical regression manifest containing at least
   `cuads13.aig`, `cutarb32ro.aig`, `cutf1ro.aig`, `cuabq8fro.aig`, and
   `cuffl11.aig`.
5. Use the 24-case pilot only to reject ideas quickly. Do not accept an idea
   until a complete 223-case run has zero missing cases.
6. Compare solved sets first, then PAR-2, then runtime over common solves.
7. For any successful front end, run baseline-fallback and learned-fallback
   ablations under identical phase budgets.
8. Snapshot the binary and runner for every run; never rebuild a run-local
   artifact.
9. Keep cancelled and partial runs in the inventory, but label them excluded
   and never mix them into headline tables.

## Files to carry forward

The reusable assets are the benchmark manifests, submission/summarization
scripts, frozen baseline metadata, `RESULTS.md`, this postmortem, and
`EXPERIMENTS.xlsx`. Scheduler implementation commits should be cherry-picked
only when a new hypothesis explicitly needs them; do not carry all experimental
scheduler changes into a clean branch by default.
