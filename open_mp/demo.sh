#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"

for command_name in g++ pkg-config; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: required command '$command_name' was not found." >&2
        exit 1
    }
done
pkg-config --exists opencv4 || {
    echo "Error: OpenCV 4 development files (opencv4.pc) were not found by pkg-config." >&2
    exit 1
}

printf '%s\n' '=== Git status ==='
if command -v git >/dev/null 2>&1; then
    git -C "$repo_dir" status --short --branch
else
    echo "git is not available in this environment; skipping repository status."
fi
printf '%s\n' '=== Recent commits ==='
if command -v git >/dev/null 2>&1; then
    git -C "$repo_dir" log -5 --oneline
else
    echo "git is not available in this environment; skipping commit log."
fi

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
omp_bin="$work_dir/mp"
opencv_flags="$(pkg-config --cflags --libs opencv4)"

printf '%s\n' '=== Compile using the specification command ==='
if ! g++ "$script_dir/mp.cpp" --openmp -o "$omp_bin" $opencv_flags; then
    echo "The specification flag --openmp is unsupported by this GCC; recompiling with GCC's -fopenmp." >&2
    g++ "$script_dir/mp.cpp" -fopenmp -o "$omp_bin" $opencv_flags
fi

cases=(
    'sprint|1024|1024|1000|-0.75|0.1|0.1'
    'smoke|800|600|500|-0.75|0.1|0.1'
)
for test_case in "${cases[@]}"; do
    IFS='|' read -r label w h k cR cI vW <<< "$test_case"
    for thread_count in 1 2 4 8; do
        printf '\n=== case=%s threads=%s ===\n' "$label" "$thread_count"
        OMP_NUM_THREADS="$thread_count" "$omp_bin" \
            "$w" "$h" "$k" "$cR" "$cI" "$vW" \
            "$work_dir/${label}-omp${thread_count}.jpg" \
            > "$work_dir/${label}-omp${thread_count}.txt"
        cat "$work_dir/${label}-omp${thread_count}.txt"
    done
done
