#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"

for command_name in git g++ pkg-config sha256sum awk; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: required command '$command_name' was not found." >&2
        exit 1
    }
done
pkg-config --exists opencv4 || {
    echo "Error: OpenCV 4 development files were not found by pkg-config." >&2
    exit 1
}

printf '%s\n' '=== Git status ==='
git -C "$repo_dir" status --short --branch
printf '%s\n' '=== Recent commits ==='
git -C "$repo_dir" log -5 --oneline

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
serial_bin="$work_dir/serial"
avx2_bin="$work_dir/avx2"
opencv_flags="$(pkg-config --cflags --libs opencv4)"

printf '%s\n' '=== Compile serial baseline ==='
g++ -O2 "$repo_dir/serial/serial_corrected.cpp" -o "$serial_bin" $opencv_flags
printf '%s\n' '=== Compile AVX2 with the specification command ==='
g++ -O2 -mavx2 "$script_dir/avx2.cpp" -o "$avx2_bin" $opencv_flags

cases=(
    'tail-1|1|2|100|-0.75|0.1|0.1'
    'tail-2|2|3|100|-0.75|0.1|0.1'
    'tail-3|3|2|100|-0.75|0.1|0.1'
    'tail-4|4|2|100|-0.75|0.1|0.1'
    'tail-5|5|3|100|-0.75|0.1|0.1'
    'tail-7|7|5|100|-0.75|0.1|0.1'
    'tail-8|8|3|100|-0.75|0.1|0.1'
    'tail-9|9|4|100|-0.75|0.1|0.1'
    'k-1|7|5|1|-0.75|0.1|0.1'
    'interior|9|5|500|0.0|0.0|0.01'
    'exterior|9|5|500|3.0|3.0|0.1'
    'sprint|1024|1024|1000|-0.75|0.1|0.1'
    'abyss|2160|2160|50000|0.0|0.0|0.5'
)

for test_case in "${cases[@]}"; do
    IFS='|' read -r label w h k cR cI vW <<< "$test_case"
    printf '\n=== case=%s dimensions=%sx%s ===\n' "$label" "$w" "$h"
    "$serial_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$work_dir/$label-serial.jpg" > "$work_dir/$label-serial.txt"
    "$avx2_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$work_dir/$label-avx2.jpg" > "$work_dir/$label-avx2.txt"
    cat "$work_dir/$label-serial.txt"
    cat "$work_dir/$label-avx2.txt"
    serial_sha="$(sha256sum "$work_dir/$label-serial.jpg" | awk '{print $1}')"
    avx2_sha="$(sha256sum "$work_dir/$label-avx2.jpg" | awk '{print $1}')"
    if [[ "$serial_sha" != "$avx2_sha" ]]; then
        echo "Correctness failure: $label output differs from serial." >&2
        exit 1
    fi
    printf 'SHA-256 match: yes (%s)\n' "$serial_sha"
done
