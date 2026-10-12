#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"
results_file="${1:-$script_dir/output/benchmark-results.csv}"
readme_file="${2:-$script_dir/README.md}"

for command_name in awk grep git; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: required command '$command_name' was not found." >&2
        exit 1
    }
done

[[ -f "$results_file" ]] || {
    echo "Error: benchmark CSV was not found: $results_file" >&2
    exit 1
}

expected_header='case,w,h,k,cR,cI,vW,serial_processing_ms,serial_output_ms,cuda_processing_ms,cuda_output_ms,cuda_kernel_ms,gpu_name,block_x,block_y,serial_sha256,cuda_sha256,equals_serial'
IFS= read -r actual_header < "$results_file"
[[ "$actual_header" == "$expected_header" ]] || {
    echo "Error: unexpected CSV header in $results_file" >&2
    exit 1
}

awk -F, '
BEGIN {
    split("sprint resolution abyss chaos needle denormal universal", labels, " ")
    for (i in labels) required[labels[i]] = 1
    failed = 0
}
NR == 1 { next }
{
    if (NF != 18) {
        print "Error: row " NR " has " NF " columns; expected 18." > "/dev/stderr"
        failed = 1
        next
    }
    label = $1
    if (!(label in required)) {
        print "Error: unknown case " label "." > "/dev/stderr"
        failed = 1
    }
    seen[label]++
    for (i = 8; i <= 11; ++i) {
        if ($i !~ /^[0-9]+$/) {
            print "Error: case " label " has invalid integer timing in column " i "." > "/dev/stderr"
            failed = 1
        }
    }
    if ($12 != "na" && $12 !~ /^[0-9]+([.][0-9]+)?$/) {
        print "Error: case " label " has invalid cuda_kernel_ms." > "/dev/stderr"
        failed = 1
    }
    if ($13 == "" || $13 == "na") {
        print "Error: case " label " has no GPU metadata." > "/dev/stderr"
        failed = 1
    }
    if ($14 != "16" || $15 != "16") {
        print "Error: case " label " does not use the release block 16 x 16." > "/dev/stderr"
        failed = 1
    }
    if (length($16) != 64 || $16 !~ /^[0-9a-fA-F]+$/ ||
        length($17) != 64 || $17 !~ /^[0-9a-fA-F]+$/) {
        print "Error: case " label " has an invalid SHA-256 value." > "/dev/stderr"
        failed = 1
    }
    if ($16 != $17 || $18 != "yes") {
        print "Error: case " label " does not match the serial output." > "/dev/stderr"
        failed = 1
    }
    if (($8 + 0) > 0 && ($10 + 0) > 0 && ($8 + 0) / ($10 + 0) > 1.0)
        has_speedup = 1
}
END {
    for (label in required) {
        if (seen[label] != 1) {
            print "Error: expected exactly one row for case " label "." > "/dev/stderr"
            failed = 1
        }
    }
    if (!has_speedup) {
        print "Error: no case is faster than serial based on Processing time." > "/dev/stderr"
        failed = 1
    }
    exit failed
}' "$results_file"

if grep -Eni 'BENCHMARK_RESULTS_PENDING|pending GPU run|MPI_Gather|world_size|Parallel Version \(MPI\)|Name [1-4]|ID[1-4]|path/to' "$readme_file"; then
    echo "Error: README still contains a pending marker or stale template text." >&2
    exit 1
fi

tracked_artifacts="$(git -C "$repo_dir" ls-files \
    'cuda/cuda' 'cuda/output/benchmark/**' 'cuda/output/*.jpg' 'cuda/output/*.txt')"
[[ -z "$tracked_artifacts" ]] || {
    echo "Error: generated CUDA artifacts are tracked by Git:" >&2
    printf '%s\n' "$tracked_artifacts" >&2
    exit 1
}

echo "PASS: seven official CUDA cases are present and match serial output."
echo "PASS: at least one case is faster than serial."
echo "PASS: README has no pending result markers or MPI template residue."
echo "PASS: no CUDA binary, benchmark JPG, or benchmark log is tracked by Git."
