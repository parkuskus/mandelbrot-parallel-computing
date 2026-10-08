#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"
results_file="${1:-$script_dir/output/benchmark-results.csv}"
case_filter="${CASES:-sprint resolution abyss chaos needle denormal universal}"

if [[ "$results_file" != /* ]]; then
    results_file="$repo_dir/$results_file"
fi
artifacts_dir="${ARTIFACTS_DIR:-$(dirname "$results_file")/benchmark}"
if [[ "$artifacts_dir" != /* ]]; then
    artifacts_dir="$repo_dir/$artifacts_dir"
fi

for command_name in g++ pkg-config sha256sum awk; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: required command '$command_name' was not found." >&2
        exit 1
    }
done
pkg-config --exists opencv4 || {
    echo "Error: OpenCV 4 development files were not found by pkg-config." >&2
    exit 1
}

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$(dirname "$results_file")" "$artifacts_dir"

serial_bin="$work_dir/serial"
avx2_bin="$work_dir/avx2"
opencv_flags="$(pkg-config --cflags --libs opencv4)"
g++ -O2 "$repo_dir/serial/serial_corrected.cpp" -o "$serial_bin" $opencv_flags
g++ -O2 -mavx2 "$script_dir/avx2.cpp" -o "$avx2_bin" $opencv_flags

extract_timing() {
    local label="$1"
    local report="$2"
    awk -v label="$label" '$1 == label { print $3; exit }' "$report"
}

header='case,w,h,k,cR,cI,vW,serial_processing_ms,serial_output_ms,avx2_processing_ms,avx2_output_ms,serial_sha256,avx2_sha256,equals_serial'
printf '%s\n' "$header" > "$results_file"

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
(( ${#selected_cases[@]} > 0 )) || {
    echo 'Error: CASES must contain at least one case.' >&2
    exit 1
}

for selected_case in "${selected_cases[@]}"; do
    case_data=''
    for candidate in "${all_cases[@]}"; do
        if [[ "${candidate%%|*}" == "$selected_case" ]]; then
            case_data="$candidate"
            break
        fi
    done
    [[ -n "$case_data" ]] || {
        echo "Error: unknown case '$selected_case'. Choose from sprint resolution abyss chaos needle denormal universal." >&2
        exit 1
    }

    IFS='|' read -r label w h k cR cI vW <<< "$case_data"
    echo "Benchmark: $label" >&2
    case_dir="$artifacts_dir/$label"
    mkdir -p "$case_dir"
    serial_image="$case_dir/serial.jpg"
    avx2_image="$case_dir/avx2.jpg"
    serial_report="$case_dir/serial.txt"
    avx2_report="$case_dir/avx2.txt"

    "$serial_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$serial_image" > "$serial_report"
    "$avx2_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$avx2_image" > "$avx2_report"

    [[ -s "$serial_image" && -s "$avx2_image" ]] || {
        echo "Error: output image missing or empty for '$label'." >&2
        exit 1
    }

    serial_processing="$(extract_timing Processing "$serial_report")"
    serial_output="$(extract_timing Output "$serial_report")"
    avx2_processing="$(extract_timing Processing "$avx2_report")"
    avx2_output="$(extract_timing Output "$avx2_report")"
    [[ -n "$serial_processing" && -n "$serial_output" && -n "$avx2_processing" && -n "$avx2_output" ]] || {
        echo "Error: could not read timing fields for '$label'." >&2
        exit 1
    }

    serial_sha="$(sha256sum "$serial_image" | awk '{print $1}')"
    avx2_sha="$(sha256sum "$avx2_image" | awk '{print $1}')"
    if [[ "$serial_sha" != "$avx2_sha" ]]; then
        echo "Correctness failure: AVX2 output differs from serial for '$label' ($w x $h, k=$k)." >&2
        exit 1
    fi

    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,yes\n' \
        "$label" "$w" "$h" "$k" "$cR" "$cI" "$vW" \
        "$serial_processing" "$serial_output" "$avx2_processing" "$avx2_output" \
        "$serial_sha" "$avx2_sha" >> "$results_file"
done

echo "Benchmark results saved to $results_file" >&2
