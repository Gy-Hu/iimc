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
first_seconds=${PORTFOLIO_FIRST_SECONDS:-700}
first_schedule=${PORTFOLIO_FIRST_SCHEDULE:-distance}
second_schedule=${PORTFOLIO_SECOND_SCHEDULE:-learned-global}
second_iimc_bin=${PORTFOLIO_SECOND_BIN:-${iimc_bin}}

if [[ -z "${index}" ]]; then
  echo "LSB_JOBINDEX is not set; run this script through an LSF job array" >&2
  exit 2
fi
if (( first_seconds <= 0 || first_seconds >= timeout_seconds )); then
  echo "PORTFOLIO_FIRST_SECONDS must be between 1 and TIMEOUT_SECONDS-1" >&2
  exit 2
fi
if [[ ! "${first_schedule}" =~ ^(baseline|fcbmc|random|distance|learned-global|learned-safe|learned-distance)$ ||
      ! "${second_schedule}" =~ ^(baseline|fcbmc|random|distance|learned-global|learned-safe|learned-distance)$ ]]; then
  echo "unsupported portfolio schedule" >&2
  exit 2
fi
if [[ ! -x "${second_iimc_bin}" ]]; then
  echo "second IImc binary not found or not executable: ${second_iimc_bin}" >&2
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
phase1_out="${stdout_file}.phase1"
phase2_out="${stdout_file}.phase2"
phase1_err="${stderr_file}.phase1"
phase2_err="${stderr_file}.phase2"

mkdir -p "${run_dir}/stdout" "${run_dir}/stderr" "${run_dir}/results"
export LD_LIBRARY_PATH="${lib_dir}:${LD_LIBRARY_PATH:-}"
if [[ "${FAIR_STATS:-0}" == "1" ]]; then
  mkdir -p "${run_dir}/stats"
fi

run_phase() {
  local wall_budget=$1
  local fair_budget=$2
  local schedule=$3
  local output=$4
  local error=$5
  local solver=$6
  shift 6
  if [[ "${schedule}" == "baseline" ]]; then
    if [[ "${FAIR_STATS:-0}" == "1" ]]; then
      echo "FAIR_STATS is unavailable for the baseline binary" >&2
      return 2
    fi
    timeout --signal=TERM --kill-after=10s "${wall_budget}s" \
      "${solver}" -v 0 -r "${seed}" -t fair \
      --fair_timeout "${fair_budget}" --thread_limit 1 "$@" \
      "${benchmark}" >"${output}" 2>"${error}"
  elif [[ "${schedule}" == "fcbmc" ]]; then
    if [[ "${FAIR_STATS:-0}" == "1" ]]; then
      echo "FAIR_STATS is unavailable for FCBMC" >&2
      return 2
    fi
    timeout --signal=TERM --kill-after=10s "${wall_budget}s" \
      "${solver}" -v 0 -r "${seed}" -t fcbmc \
      --fcbmc_timeout "${fair_budget}" --thread_limit 1 "$@" \
      "${benchmark}" >"${output}" 2>"${error}"
  elif [[ "${FAIR_STATS:-0}" == "1" ]]; then
    timeout --signal=TERM --kill-after=10s "${wall_budget}s" \
      "${solver}" -v 0 -r "${seed}" -t fair \
      --fair_timeout "${fair_budget}" --thread_limit 1 \
      --fair_stats "${run_dir}/stats/${case_id}.${schedule}.tsv" \
      "$@" --fair_schedule "${schedule}" \
      "${benchmark}" >"${output}" 2>"${error}"
  else
    timeout --signal=TERM --kill-after=10s "${wall_budget}s" \
      "${solver}" -v 0 -r "${seed}" -t fair \
      --fair_timeout "${fair_budget}" --thread_limit 1 \
      "$@" --fair_schedule "${schedule}" \
      "${benchmark}" >"${output}" 2>"${error}"
  fi
}

start=$(date +%s.%N)
set +e
run_phase "${first_seconds}" "${first_seconds}" "${first_schedule}" \
  "${phase1_out}" "${phase1_err}" "${iimc_bin}" "$@"
exit_code=$?
phase1_result=$(awk '/^[012]$/ { value=$0 } END { print value }' "${phase1_out}")

if [[ "${phase1_result}" != "0" && "${phase1_result}" != "1" ]]; then
  now=$(date +%s.%N)
  remaining=$(awk -v start="${start}" -v now="${now}" \
    -v total="${timeout_seconds}" \
    'BEGIN { value = total - (now - start); if (value < 0) value = 0; printf "%.3f", value }')
  remaining_int=$(awk -v value="${remaining}" \
    'BEGIN { integer = int(value); if (integer < 1) integer = 1; print integer }')
  run_phase "${remaining}" "${remaining_int}" "${second_schedule}" \
    "${phase2_out}" "${phase2_err}" "${second_iimc_bin}" "$@"
  exit_code=$?
fi
set -e

cat "${phase1_out}" >"${stdout_file}"
cat "${phase1_err}" >"${stderr_file}"
if [[ -f "${phase2_out}" ]]; then
  cat "${phase2_out}" >>"${stdout_file}"
  cat "${phase2_err}" >>"${stderr_file}"
fi

end=$(date +%s.%N)
wall_seconds=$(awk -v start="${start}" -v end="${end}" \
  'BEGIN { printf "%.6f", end-start }')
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
  "${wall_seconds}" "${benchmark}" >"${tmp_result}"
mv "${tmp_result}" "${result_file}"
