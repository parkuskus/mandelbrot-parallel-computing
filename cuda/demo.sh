#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"

for command_name in git nvcc g++ pkg-config awk; do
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

printf '%s\n' '=== Git status ==='
git -C "$repo_dir" status --short --branch
printf '%s\n' '=== Recent commits ==='
git -C "$repo_dir" log -5 --oneline

printf '\n%s\n' '=== GPU ==='
if command -v nvidia-smi >/dev/null 2>&1; then
    nvidia-smi --query-gpu=name,memory.total,driver_version,compute_cap --format=csv
else
    echo 'nvidia-smi not available; the CUDA program prints the device it uses.'
fi
nvcc --version | tail -2

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
serial_bin="$work_dir/serial"
cuda_bin="$work_dir/cuda"
opencv_flags="$(pkg-config --cflags --libs opencv4)"

printf '\n%s\n' '=== Compile serial baseline ==='
echo 'g++ serial/serial_corrected.cpp -o serial `pkg-config --cflags --libs opencv4`'
g++ "$repo_dir/serial/serial_corrected.cpp" -o "$serial_bin" $opencv_flags
printf '%s\n' '=== Compile CUDA with the specification command (from cuda/) ==='
echo 'nvcc cuda.cu -o cuda `pkg-config --cflags --libs opencv4`'
(cd "$script_dir" && nvcc cuda.cu -o "$cuda_bin" $opencv_flags)

ms() { awk -v label="$1" '$1 == label { print $3; exit }' "$2"; }

cases=(
    'pixel-1x1|1|1|100|-0.75|0.1|0.1'
    'small-5x3|5|3|100|-0.75|0.1|0.1'
    'small-7x5|7|5|100|-0.75|0.1|0.1'
    'block-edge-16x9|16|9|100|-0.75|0.1|0.1'
    'block-edge-17x33|17|33|200|-0.75|0.0|2.0'
    'k-1|7|5|1|-0.75|0.1|0.1'
    'interior|9|5|500|0.0|0.0|0.01'
    'exterior|9|5|500|2.0|2.0|0.1'
    'sprint|1024|1024|1000|-0.75|0.1|0.1'
    'chaos|2160|2160|15000|-0.7436438870371587|0.13182590420531197|0.0000000005'
)

for test_case in "${cases[@]}"; do
    IFS='|' read -r label w h k cR cI vW <<< "$test_case"
    printf '\n=== case=%s %sx%s k=%s ===\n' "$label" "$w" "$h" "$k"
    "$serial_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$work_dir/$label-serial.jpg" > "$work_dir/$label-serial.txt"
    "$cuda_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$work_dir/$label-cuda.jpg" > "$work_dir/$label-cuda.txt"
    if [[ "$w" -ge 1000 ]]; then
        cat "$work_dir/$label-serial.txt" "$work_dir/$label-cuda.txt"
    fi
    serial_sha="$(sha256 "$work_dir/$label-serial.jpg")"
    cuda_sha="$(sha256 "$work_dir/$label-cuda.jpg")"
    if [[ "$serial_sha" != "$cuda_sha" ]]; then
        echo "Correctness failure: $label output differs from serial." >&2
        echo "  serial $serial_sha" >&2
        echo "  cuda   $cuda_sha" >&2
        exit 1
    fi
    sp="$(ms Processing "$work_dir/$label-serial.txt")" cp="$(ms Processing "$work_dir/$label-cuda.txt")"
    so="$(ms Output "$work_dir/$label-serial.txt")" co="$(ms Output "$work_dir/$label-cuda.txt")"
    printf 'SHA-256 match: yes (%s)\n' "$serial_sha"
    printf 'Processing serial=%s ms cuda=%s ms | Output serial=%s ms cuda=%s ms | speedup=%s\n' \
        "$sp" "$cp" "$so" "$co" \
        "$(awk -v s="$sp" -v c="$cp" 'BEGIN { if (s > 0 && c > 0) printf "%.2fx", s / c; else print "n/a (<1 ms)" }')"
done

printf '\n%s\n' '=== CUDA kernel (include/mandelbrot.cuh) ==='
awk '/__global__ void mandelbrotKernel/,/^}/' "$script_dir/include/mandelbrot.cuh"
printf '%s\n' '=== Launch configuration (cuda.cu) ==='
grep -n -A3 'const dim3 block' "$script_dir/cuda.cu"
