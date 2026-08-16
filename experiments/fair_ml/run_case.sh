#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -lt 6 ]]; then
  echo "usage: $0 MANIFEST RUN_DIR IIMC_BIN LIB_DIR TIMEOUT_SECONDS SEED [IIMC_ARG ...]" >&2
  exit 2
fi

manifest=$1
run_dir=$2
iimc_bin=$3
lib_dir=$4
timeout_seconds=$5
seed=$6
shift 6
index=${LSB_JOBINDEX:-}

if [[ -z "${index}" ]]; then
  echo "LSB_JOBINDEX is not set; run this script through an LSF job array" >&2
  exit 2
fi

benchmark=$(sed -n "${index}p" "${manifest}")
if [[ -z "${benchmark}" || ! -f "${benchmark}" ]]; then
  echo "invalid benchmark at manifest index ${index}: ${benchmark}" >&2
  exit 2
fi

case_name=$(basename "${benchmark}")
case_id=$(printf '%04d_%s' "${index}" "${case_name}")
stdout_file="${run_dir}/stdout/${case_id}.out"
stderr_file="${run_dir}/stderr/${case_id}.err"
result_file="${run_dir}/results/${case_id}.tsv"
tmp_result="${result_file}.tmp.$$"

mkdir -p "${run_dir}/stdout" "${run_dir}/stderr" "${run_dir}/results"
export LD_LIBRARY_PATH="${lib_dir}:${LD_LIBRARY_PATH:-}"

if [[ "${FAIR_STATS:-0}" == "1" ]]; then
  mkdir -p "${run_dir}/stats"
fi

start=$(date +%s.%N)
set +e
if [[ "${FAIR_STATS:-0}" == "1" ]]; then
  timeout --signal=TERM --kill-after=10s "${timeout_seconds}s" \
    "${iimc_bin}" -v 0 -r "${seed}" -t fair \
    --fair_timeout "${timeout_seconds}" --thread_limit 1 \
    --fair_stats "${run_dir}/stats/${case_id}.tsv" "$@" \
    "${benchmark}" >"${stdout_file}" 2>"${stderr_file}"
else
  timeout --signal=TERM --kill-after=10s "${timeout_seconds}s" \
    "${iimc_bin}" -v 0 -r "${seed}" -t fair \
    --fair_timeout "${timeout_seconds}" --thread_limit 1 "$@" \
    "${benchmark}" >"${stdout_file}" 2>"${stderr_file}"
fi
exit_code=$?
set -e
end=$(date +%s.%N)
wall_seconds=$(awk -v start="${start}" -v end="${end}" 'BEGIN { printf "%.6f", end-start }')
result=$(awk '/^[012]$/ { value=$0 } END { print value }' "${stdout_file}")
if [[ "${result}" != "0" && "${result}" != "1" && "${result}" != "2" ]]; then
  result=2
fi
if [[ "${result}" == "0" || "${result}" == "1" ]]; then
  solved=1
else
  solved=0
fi

printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
  "${index}" "${case_name}" "${result}" "${solved}" "${exit_code}" \
  "${wall_seconds}" "${benchmark}" > "${tmp_result}"
mv "${tmp_result}" "${result_file}"
