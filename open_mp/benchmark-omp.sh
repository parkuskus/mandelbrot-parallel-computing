#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"
results_file="${1:-$script_dir/output/benchmark-results.csv}"
artifacts_dir="${ARTIFACTS_DIR:-$(dirname "$results_file")/benchmark}"
thread_counts="${THREAD_COUNTS:-1 2 4 8}"
case_filter="${CASES:-sprint resolution abyss chaos needle denormal universal}"

for command_name in g++ pkg-config sha256sum awk; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: required command '$command_name' was not found." >&2
        exit 1
    }
done
pkg-config --exists opencv4 || {
    echo "Error: OpenCV 4 development files (opencv4.pc) were not found by pkg-config." >&2
    exit 1
}

read -r -a thread_array <<< "$thread_counts"
(( ${#thread_array[@]} > 0 )) || {
    echo "Error: THREAD_COUNTS must contain at least one thread count." >&2
    exit 1
}
for thread_count in "${thread_array[@]}"; do
    [[ "$thread_count" =~ ^[1-9][0-9]*$ ]] || {
        echo "Error: invalid thread count '$thread_count'." >&2
        exit 1
    }
done

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$(dirname "$results_file")" "$artifacts_dir"

serial_bin="$work_dir/serial"
omp_bin="$work_dir/mp"
opencv_flags="$(pkg-config --cflags --libs opencv4)"
g++ "$repo_dir/serial/serial_corrected.cpp" -o "$serial_bin" $opencv_flags
g++ "$script_dir/mp.cpp" -fopenmp -o "$omp_bin" $opencv_flags

extract_timing() {
    local label="$1"
    local report="$2"
    awk -v label="$label" '$1 == label { print $3; exit }' "$report"
}

header='case,w,h,k,cR,cI,vW,serial_processing_ms,serial_output_ms'
for thread_count in "${thread_array[@]}"; do
    header+=",omp${thread_count}_processing_ms,omp${thread_count}_output_ms"
done
header+=",serial_sha256"
for thread_count in "${thread_array[@]}"; do
    header+=",omp${thread_count}_sha256,omp${thread_count}_equals_serial"
done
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
failures=0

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
    serial_report="$case_dir/serial.txt"
    "$serial_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" "$serial_image" > "$serial_report"
    serial_processing="$(extract_timing Processing "$serial_report")"
    serial_output="$(extract_timing Output "$serial_report")"
    serial_sha="$(sha256sum "$serial_image" | awk '{print $1}')"

    row="$label,$w,$h,$k,$cR,$cI,$vW,$serial_processing,$serial_output"
    omp_results=()
    for thread_count in "${thread_array[@]}"; do
        omp_image="$case_dir/omp${thread_count}.jpg"
        omp_report="$case_dir/omp${thread_count}.txt"
        OMP_NUM_THREADS="$thread_count" "$omp_bin" \
            "$w" "$h" "$k" "$cR" "$cI" "$vW" "$omp_image" > "$omp_report"

        actual_threads="$(awk '$1 == "Threads" { print $3; exit }' "$omp_report")"
        [[ "$actual_threads" == "$thread_count" ]] || {
            echo "Error: requested $thread_count threads for '$label', program reported '${actual_threads:-missing}'." >&2
            exit 1
        }
        processing="$(extract_timing Processing "$omp_report")"
        output="$(extract_timing Output "$omp_report")"
        checksum="$(sha256sum "$omp_image" | awk '{print $1}')"
        if [[ "$checksum" == "$serial_sha" ]]; then
            equals_serial=yes
        else
            equals_serial=no
            failures=$((failures + 1))
            echo "Correctness failure: $label with $thread_count threads differs from serial." >&2
        fi
        row+=",$processing,$output"
        omp_results+=("$checksum" "$equals_serial")
    done

    row+=",$serial_sha"
    for result in "${omp_results[@]}"; do
        row+=",$result"
    done
    printf '%s\n' "$row" >> "$results_file"
done

if (( failures > 0 )); then
    echo "Error: $failures OpenMP output(s) did not match serial; see $results_file." >&2
    exit 1
fi
echo "Benchmark results saved to $results_file" >&2
