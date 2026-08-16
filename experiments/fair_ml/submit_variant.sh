#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_dir=$(cd "${script_dir}/../.." && pwd)
manifest=${MANIFEST:-"${script_dir}/workloads/hwmcc17-live.manifest"}
run_label=${RUN_LABEL:-pilot}
queue=${QUEUE:-bmcpu}
timeout_seconds=${TIMEOUT_SECONDS:-60}
max_parallel=${MAX_PARALLEL:-40}
memory_mb=${MEMORY_MB:-16384}
seed=${SEED:-1}
array_chunk=${ARRAY_CHUNK:-120}
fair_stats=${FAIR_STATS:-1}
pending_ceiling=${PENDING_CEILING:-145}
pending_poll_seconds=${PENDING_POLL_SECONDS:-30}
runner=${RUNNER:-"${script_dir}/run_case.sh"}
portfolio_first_seconds=${PORTFOLIO_FIRST_SECONDS:-}
portfolio_first_schedule=${PORTFOLIO_FIRST_SCHEDULE:-}
portfolio_second_schedule=${PORTFOLIO_SECOND_SCHEDULE:-}
iimc_source=${IIMC_BIN:-"${repo_dir}/iimc"}
second_iimc_source=${SECOND_IIMC_BIN:-}

git_repo() {
  (cd "${repo_dir}" && git "$@")
}

if [[ ! "${run_label}" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "RUN_LABEL may contain only letters, digits, dot, underscore, and dash" >&2
  exit 2
fi
if [[ ! -f "${manifest}" ]]; then
  echo "manifest not found: ${manifest}" >&2
  exit 2
fi
if [[ ! -x "${iimc_source}" ]]; then
  echo "IImc binary not found or not executable: ${iimc_source}" >&2
  exit 2
fi
if [[ -n "${second_iimc_source}" && ! -x "${second_iimc_source}" ]]; then
  echo "second IImc binary not found or not executable: ${second_iimc_source}" >&2
  exit 2
fi
if [[ ! -x "${runner}" ]]; then
  echo "runner not found or not executable: ${runner}" >&2
  exit 2
fi
if [[ "${array_chunk}" -le 0 || "${array_chunk}" -gt 150 ]]; then
  echo "ARRAY_CHUNK must be between 1 and the cluster array limit (150)" >&2
  exit 2
fi
if [[ "${pending_ceiling}" -le 0 ]]; then
  echo "PENDING_CEILING must be positive" >&2
  exit 2
fi
if [[ "${fair_stats}" != "0" && "${fair_stats}" != "1" ]]; then
  echo "FAIR_STATS must be 0 or 1" >&2
  exit 2
fi

pending_jobs() {
  bjobs -a -u "${USER}" 2>/dev/null |
    awk 'NR > 1 && $3 == "PEND" { count++ } END { print count + 0 }'
}

wait_for_pending_capacity() {
  local new_jobs=$1
  local pending
  while true; do
    pending=$(pending_jobs)
    if (( pending + new_jobs <= pending_ceiling )); then
      return
    fi
    echo "waiting for pending capacity: current=${pending}, new=${new_jobs}, ceiling=${pending_ceiling}" >&2
    sleep "${pending_poll_seconds}"
  done
}

case_count=$(wc -l < "${manifest}" | tr -d ' ')
if [[ "${case_count}" -eq 0 ]]; then
  echo "empty manifest: ${manifest}" >&2
  exit 2
fi

commit=$(git_repo rev-parse --short HEAD)
timestamp=$(date -u +%Y%m%dT%H%M%SZ)
run_name="${run_label}_${commit}_${timestamp}"
run_dir="${script_dir}/runs/${run_name}"
mkdir -p "${run_dir}/lsf" "${run_dir}/stdout" \
  "${run_dir}/stderr" "${run_dir}/results"
if [[ "${fair_stats}" == "1" ]]; then
  mkdir -p "${run_dir}/stats"
fi

cp "${iimc_source}" "${run_dir}/iimc-run"
chmod +x "${run_dir}/iimc-run"
second_iimc_run=
if [[ -n "${second_iimc_source}" ]]; then
  second_iimc_run="${run_dir}/iimc-second"
  cp "${second_iimc_source}" "${second_iimc_run}"
  chmod +x "${second_iimc_run}"
  sha256sum "${second_iimc_run}" > "${run_dir}/second-binary.sha256"
fi
cp "${runner}" "${run_dir}/runner.sh"
chmod +x "${run_dir}/runner.sh"
cp "${manifest}" "${run_dir}/manifest.txt"
git_repo diff --binary > "${run_dir}/source.diff"
git_repo status --short > "${run_dir}/git-status.txt"
sha256sum "${run_dir}/iimc-run" > "${run_dir}/binary.sha256"

wall_minutes=$(((timeout_seconds + 10 + 59) / 60 + 1))
{
  echo "kind=${run_label}"
  echo "git_commit=$(git_repo rev-parse HEAD)"
  echo "queue=${queue}"
  echo "timeout_seconds=${timeout_seconds}"
  echo "outer_timeout_seconds=${timeout_seconds}"
  echo "max_parallel=${max_parallel}"
  echo "memory_mb=${memory_mb}"
  echo "seed=${seed}"
  echo "case_count=${case_count}"
  echo "array_chunk=${array_chunk}"
  echo "pending_ceiling=${pending_ceiling}"
  echo "fair_stats=${fair_stats}"
  echo "runner=$(basename "${runner}")"
  echo "portfolio_first_seconds=${portfolio_first_seconds}"
  echo "portfolio_first_schedule=${portfolio_first_schedule}"
  echo "portfolio_second_schedule=${portfolio_second_schedule}"
  echo "iimc_source=${iimc_source}"
  echo "second_iimc_source=${second_iimc_source}"
  printf 'extra_iimc_args='
  if (( $# > 0 )); then
    printf '%q ' "$@"
  fi
  printf '\n'
  echo "submitted_from=$(hostname -f)"
  echo "submitted_at_utc=${timestamp}"
} > "${run_dir}/metadata.txt"

for (( start=1; start<=case_count; start+=array_chunk )); do
  end=$((start + array_chunk - 1))
  if (( end > case_count )); then
    end=${case_count}
  fi
  chunk_size=$((end - start + 1))
  wait_for_pending_capacity "${chunk_size}"

  job_name="fair_${run_label}_${timestamp}[${start}-${end}]%${max_parallel}"
  submit_output=$(bsub \
    -q "${queue}" \
    -J "${job_name}" \
    -n 1 \
    -R "span[hosts=1] rusage[mem=${memory_mb}]" \
    -M "${memory_mb}" \
    -W "${wall_minutes}" \
    -oo "${run_dir}/lsf/%J.%I.out" \
    -eo "${run_dir}/lsf/%J.%I.err" \
    env FAIR_STATS="${fair_stats}" \
    PORTFOLIO_FIRST_SECONDS="${portfolio_first_seconds}" \
    PORTFOLIO_FIRST_SCHEDULE="${portfolio_first_schedule}" \
    PORTFOLIO_SECOND_SCHEDULE="${portfolio_second_schedule}" \
    PORTFOLIO_SECOND_BIN="${second_iimc_run}" \
    "${run_dir}/runner.sh" \
    "${run_dir}/manifest.txt" \
    "${run_dir}" \
    "${run_dir}/iimc-run" \
    "${repo_dir}/lib" \
    "${timeout_seconds}" \
    "${seed}" \
    "$@")

  printf '%s\n' "${submit_output}" | tee -a "${run_dir}/submission.txt"
done
echo "run_dir=${run_dir}"
