#!/usr/bin/env bash
set -euo pipefail
shopt -s inherit_errexit 2>/dev/null || true

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"

# Usage: ./benchmark-cuda.sh [results.csv]
#   CASES="sprint chaos"  subset of the official cases (default: all 7)
#   RUNS=3                runs per binary per case; the median-Processing run is kept
#   ARTIFACTS_DIR=dir     where per-case JPG/stdout files go
#   NVCC_FLAGS="..."      extra nvcc flags (default: none, the literal spec command)
results_file="${1:-$script_dir/output/benchmark-results.csv}"
[[ "$results_file" == /* ]] || results_file="$PWD/$results_file"
runs_file="${results_file%.csv}-runs.csv"
artifacts_dir="${ARTIFACTS_DIR:-$script_dir/output/benchmark}"
[[ "$artifacts_dir" == /* ]] || artifacts_dir="$PWD/$artifacts_dir"
case_filter="${CASES:-sprint resolution abyss chaos needle denormal universal}"
runs="${RUNS:-1}"
nvcc_flags="${NVCC_FLAGS:-}"

[[ "$runs" =~ ^[1-9][0-9]*$ ]] || { echo "Error: RUNS must be a positive integer." >&2; exit 1; }

for command_name in nvcc g++ pkg-config awk; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: required command '$command_name' was not found." >&2
        exit 1
    }
done
if command -v sha256sum >/dev/null 2>&1; then
    sha256() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null 2>&1; then
    sha256() { shasum -a 256 "$1" | awk '{print $1}'; }
else
    echo "Error: neither sha256sum nor shasum was found." >&2
    exit 1
fi
pkg-config --exists opencv4 || {
    echo "Error: OpenCV 4 development files were not found by pkg-config." >&2
    exit 1
}

if command -v nvidia-smi >/dev/null 2>&1; then
    echo "GPU: $(nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader | head -1)" >&2
fi
echo "nvcc: $(nvcc --version | tail -1)" >&2

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$(dirname "$results_file")" "$artifacts_dir"

serial_bin="$work_dir/serial"
cuda_bin="$work_dir/cuda"
opencv_flags="$(pkg-config --cflags --libs opencv4)"
g++ "$repo_dir/serial/serial_corrected.cpp" -o "$serial_bin" $opencv_flags
(cd "$script_dir" && nvcc $nvcc_flags cuda.cu -o "$cuda_bin" $opencv_flags)
echo "Built: g++ serial_corrected.cpp; nvcc ${nvcc_flags:+$nvcc_flags }cuda.cu" >&2

# Reads "  Label : value" lines from the program's stdout.
field() { awk -v label="$1" '$1 == label { sub(/^[^:]*:[ \t]*/, ""); print; exit }' "$2"; }

read_ms() {
    local value
    value="$(field "$1" "$2")"
    [[ "$value" =~ ^[0-9]+$ ]] || {
        echo "Error: invalid $1 time '${value}' in $2 (missing or negative)." >&2
        return 1
    }
    printf '%s' "$value"
}

# run_binary <bin> <image> <report> <case args...>; prints "processing,output,kernel,sha"
run_binary() {
    local bin="$1" image="$2" report="$3"
    shift 3
    local status=0
    "$bin" "$@" "$image" > "$report" || status=$?
    if (( status != 0 )); then
        echo "Error: $(basename "$bin") exited with status $status (args: $*)." >&2
        return 1
    fi
    [[ -s "$image" ]] || { echo "Error: $image is missing or empty." >&2; return 1; }
    local processing output kernel
    processing="$(read_ms Processing "$report")" || return 1
    output="$(read_ms Output "$report")" || return 1
    kernel="$(field Kernel "$report")"
    printf '%s,%s,%s,%s\n' "$processing" "$output" "${kernel:-na}" "$(sha256 "$image")"
}

# Picks the median-Processing line from "processing,output,kernel,sha" lines.
median_run() { sort -t, -k1,1n | awk '{ line[NR] = $0 } END { print line[int((NR + 1) / 2)] }'; }

all_cases=(
    'sprint|1024|1024|1000|-0.75|0.1|0.1'
    'resolution|8192|8192|500|1.0|0.0|0.5'
    'abyss|2160|2160|50000|0.0|0.0|0.5'
    'chaos|2160|2160|15000|-0.7436438870371587|0.13182590420531197|0.0000000005'
    'needle|4096|4096|20000|0.275|0.0|0.005'
    'denormal|2160|2160|30000|-0.7436438870371587|0.13182590420531197|0.00000001'
    'universal|8192|8192|20000|-0.088|0.654|0.001'
)
IFS=' ' read -r -a selected_cases <<< "$case_filter"
(( ${#selected_cases[@]} > 0 )) || { echo 'Error: CASES must contain at least one case.' >&2; exit 1; }

header='case,w,h,k,cR,cI,vW,serial_processing_ms,serial_output_ms,cuda_processing_ms,cuda_output_ms,cuda_kernel_ms,gpu_name,block_x,block_y,serial_sha256,cuda_sha256,equals_serial'
printf '%s\n' "$header" > "$work_dir/results.csv"
printf 'run,%s\n' "$header" > "$work_dir/runs.csv"

for selected_case in "${selected_cases[@]}"; do
    case_data=''
    for candidate in "${all_cases[@]}"; do
        [[ "${candidate%%|*}" == "$selected_case" ]] && { case_data="$candidate"; break; }
    done
    [[ -n "$case_data" ]] || {
        echo "Error: unknown case '$selected_case'. Choose from sprint resolution abyss chaos needle denormal universal." >&2
        exit 1
    }

    IFS='|' read -r label w h k cR cI vW <<< "$case_data"
    case_dir="$artifacts_dir/$label"
    mkdir -p "$case_dir"
    serial_runs='' cuda_runs=''
    for run in $(seq 1 "$runs"); do
        echo "Benchmark: $label (run $run/$runs)" >&2
        s="$(run_binary "$serial_bin" "$case_dir/serial.jpg" "$case_dir/serial-$run.txt" "$w" "$h" "$k" "$cR" "$cI" "$vW")"
        c="$(run_binary "$cuda_bin" "$case_dir/cuda.jpg" "$case_dir/cuda-$run.txt" "$w" "$h" "$k" "$cR" "$cI" "$vW")"
        if [[ "${s##*,}" != "${c##*,}" ]]; then
            echo "Correctness failure: CUDA output differs from serial for '$label' ($w x $h, k=$k, cR=$cR, cI=$cI, vW=$vW), run $run." >&2
            echo "  serial ${s##*,}" >&2
            echo "  cuda   ${c##*,}" >&2
            exit 1
        fi
        serial_runs+="$s"$'\n'
        cuda_runs+="$c"$'\n'
        gpu="$(field GPU "$case_dir/cuda-$run.txt" | tr -cs 'A-Za-z0-9' '_' | sed 's/^_*//; s/_*$//')"
        block="$(field Block "$case_dir/cuda-$run.txt")"
        block_x="${block%%x*}" block_y="${block##*x}"
        IFS=, read -r sp so _ ssha <<< "$s"
        IFS=, read -r cp co ck csha <<< "$c"
        printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,yes\n' \
            "$run" "$label" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$sp" "$so" "$cp" "$co" "$ck" \
            "${gpu:-na}" "${block_x:-na}" "${block_y:-na}" "$ssha" "$csha" >> "$work_dir/runs.csv"
    done

    IFS=, read -r sp so _ ssha <<< "$(printf '%s' "$serial_runs" | median_run)"
    IFS=, read -r cp co ck csha <<< "$(printf '%s' "$cuda_runs" | median_run)"
    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,yes\n' \
        "$label" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$sp" "$so" "$cp" "$co" "$ck" \
        "${gpu:-na}" "${block_x:-na}" "${block_y:-na}" "$ssha" "$csha" >> "$work_dir/results.csv"
done

# Only publish the CSVs once every selected case has passed.
mv "$work_dir/results.csv" "$results_file"
mv "$work_dir/runs.csv" "$runs_file"
echo "Benchmark results saved to $results_file (per-run data: $runs_file)" >&2
