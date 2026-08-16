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
array_chunk=${ARRAY_CHUNK:-120}
pending_ceiling=${PENDING_CEILING:-145}
pending_poll_seconds=${PENDING_POLL_SECONDS:-30}

git_repo() {
  (cd "${repo_dir}" && git "$@")
}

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
if [[ "${array_chunk}" -le 0 || "${array_chunk}" -gt 150 ]]; then
  echo "ARRAY_CHUNK must be between 1 and the cluster array limit (150)" >&2
  exit 2
fi
if [[ "${pending_ceiling}" -le 0 ]]; then
  echo "PENDING_CEILING must be positive" >&2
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

commit=$(git_repo rev-parse --short HEAD)
timestamp=$(date -u +%Y%m%dT%H%M%SZ)
run_name="baseline_${commit}_${timestamp}"
run_dir="${script_dir}/runs/${run_name}"
mkdir -p "${run_dir}/lsf" "${run_dir}/stdout" "${run_dir}/stderr" "${run_dir}/results"

cp "${repo_dir}/iimc" "${run_dir}/iimc-baseline"
chmod +x "${run_dir}/iimc-baseline"
cp "${manifest}" "${run_dir}/manifest.txt"
git_repo diff --binary > "${run_dir}/source.diff"
git_repo status --short > "${run_dir}/git-status.txt"
sha256sum "${run_dir}/iimc-baseline" > "${run_dir}/binary.sha256"

wall_minutes=$(((timeout_seconds + 10 + 59) / 60 + 1))
cat > "${run_dir}/metadata.txt" <<EOF
kind=baseline
git_commit=$(git_repo rev-parse HEAD)
queue=${queue}
timeout_seconds=${timeout_seconds}
outer_timeout_seconds=${timeout_seconds}
max_parallel=${max_parallel}
memory_mb=${memory_mb}
seed=${seed}
case_count=${case_count}
array_chunk=${array_chunk}
pending_ceiling=${pending_ceiling}
submitted_from=$(hostname -f)
submitted_at_utc=${timestamp}
EOF

for (( start=1; start<=case_count; start+=array_chunk )); do
  end=$((start + array_chunk - 1))
  if (( end > case_count )); then
    end=${case_count}
  fi
  chunk_size=$((end - start + 1))
  wait_for_pending_capacity "${chunk_size}"

  job_name="fair_base_${timestamp}[${start}-${end}]%${max_parallel}"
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

  printf '%s\n' "${submit_output}" | tee -a "${run_dir}/submission.txt"
done
echo "run_dir=${run_dir}"
