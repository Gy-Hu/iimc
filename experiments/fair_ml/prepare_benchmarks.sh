#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_dir=$(cd "${script_dir}/../.." && pwd)
archive=${1:-"${repo_dir}/hwmcc17-live-benchmarks.tar.xz"}
workload_dir=${2:-"${script_dir}/workloads/hwmcc17-live"}
manifest=${3:-"${script_dir}/workloads/hwmcc17-live.manifest"}

if [[ ! -f "${archive}" ]]; then
  echo "benchmark archive not found: ${archive}" >&2
  exit 2
fi

mkdir -p "${workload_dir}" "$(dirname "${manifest}")"
tar -xJf "${archive}" -C "${workload_dir}"
find "${workload_dir}" -maxdepth 1 -type f \( -name '*.aig' -o -name '*.aag' \) \
  -print | LC_ALL=C sort > "${manifest}"

count=$(wc -l < "${manifest}" | tr -d ' ')
if [[ "${count}" -eq 0 ]]; then
  echo "no AIGER cases found after extracting ${archive}" >&2
  exit 1
fi

echo "manifest=${manifest}"
echo "cases=${count}"
