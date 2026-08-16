#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_dir=$(cd "${script_dir}/../.." && pwd)
manifest=${MANIFEST:-"${script_dir}/workloads/hwmcc17-live.manifest"}
queue=${QUEUE:-bmcpu}
timeout_seconds=${TIMEOUT_SECONDS:-1000}
max_parallel=${MAX_PARALLEL:-40}
memory_mb=${MEMORY_MB:-16384}
seed=${SEED:-1}

if [[ ! -f "${manifest}" ]]; then
  echo "manifest not found; run ${script_dir}/prepare_benchmarks.sh first" >&2
  exit 2
fi
if [[ ! -x "${repo_dir}/iimc" ]]; then
  echo "IImc binary not found or not executable: ${repo_dir}/iimc" >&2
  exit 2
fi

case_count=$(wc -l < "${manifest}" | tr -d ' ')
if [[ "${case_count}" -eq 0 ]]; then
  echo "empty manifest: ${manifest}" >&2
  exit 2
fi

commit=$(git -C "${repo_dir}" rev-parse --short HEAD)
timestamp=$(date -u +%Y%m%dT%H%M%SZ)
run_name="baseline_${commit}_${timestamp}"
run_dir="${script_dir}/runs/${run_name}"
mkdir -p "${run_dir}/lsf" "${run_dir}/stdout" "${run_dir}/stderr" "${run_dir}/results"

cp "${repo_dir}/iimc" "${run_dir}/iimc-baseline"
chmod +x "${run_dir}/iimc-baseline"
cp "${manifest}" "${run_dir}/manifest.txt"
git -C "${repo_dir}" diff --binary > "${run_dir}/source.diff"
git -C "${repo_dir}" status --short > "${run_dir}/git-status.txt"
sha256sum "${run_dir}/iimc-baseline" > "${run_dir}/binary.sha256"

wall_minutes=$(((timeout_seconds + 20 + 59) / 60 + 1))
cat > "${run_dir}/metadata.txt" <<EOF
kind=baseline
git_commit=$(git -C "${repo_dir}" rev-parse HEAD)
queue=${queue}
timeout_seconds=${timeout_seconds}
outer_timeout_seconds=$((timeout_seconds + 20))
max_parallel=${max_parallel}
memory_mb=${memory_mb}
seed=${seed}
case_count=${case_count}
submitted_from=$(hostname -f)
submitted_at_utc=${timestamp}
EOF

job_name="fair_base_${timestamp}[1-${case_count}]%${max_parallel}"
submit_output=$(bsub \
  -q "${queue}" \
  -J "${job_name}" \
  -n 1 \
  -R "span[hosts=1] rusage[mem=${memory_mb}]" \
  -M "${memory_mb}" \
  -W "${wall_minutes}" \
  -oo "${run_dir}/lsf/%J.%I.out" \
  -eo "${run_dir}/lsf/%J.%I.err" \
  "${script_dir}/run_case.sh" \
  "${run_dir}/manifest.txt" \
  "${run_dir}" \
  "${run_dir}/iimc-baseline" \
  "${repo_dir}/lib" \
  "${timeout_seconds}" \
  "${seed}")

printf '%s\n' "${submit_output}" | tee "${run_dir}/submission.txt"
echo "run_dir=${run_dir}"
