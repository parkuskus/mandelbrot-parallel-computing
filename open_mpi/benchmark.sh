#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"
results_file="${1:-$script_dir/output/benchmark-results.csv}"
artifacts_dir="${ARTIFACTS_DIR:-$(dirname "$results_file")/benchmark}"
mpi_run="${MPI_RUN:-mpirun}"
process_counts="${PROCESS_COUNTS:-2 4}"
hostfile="${HOSTFILE:-}"
mpi_args=()

if [[ -n "$hostfile" ]]; then
    [[ -f "$hostfile" ]] || {
        echo "Error: hostfile '$hostfile' tidak ditemukan." >&2
        exit 1
    }
    mpi_args=(
        --hostfile "$hostfile"
        --map-by ppr:1:node
        --bind-to none
    )
fi

if [[ -n "${MPI_EXTRA_ARGS:-}" ]]; then
    read -r -a extra_args <<< "$MPI_EXTRA_ARGS"
    mpi_args+=("${extra_args[@]}")
fi

for command_name in "$mpi_run" mpic++ g++ make pkg-config sha256sum awk sort; do
    command -v "$command_name" >/dev/null 2>&1 || {
        echo "Error: command '$command_name' tidak ditemukan." >&2
        exit 1
    }
done

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$(dirname "$results_file")"
mkdir -p "$artifacts_dir"

serial_bin="$work_dir/serial"

if [[ -n "$hostfile" ]]; then
    # Pada mode multinode, path executable harus sama dan tersedia di semua node.
    # Default-nya adalah binary hasil make di working tree yang dibagikan.
    mpi_bin="${MPI_BIN:-$script_dir/mpi}"
    if [[ -z "${MPI_BIN:-}" ]]; then
        make -C "$script_dir"
    fi
    [[ -x "$mpi_bin" ]] || {
        echo "Error: MPI binary '$mpi_bin' tidak executable." >&2
        exit 1
    }

    max_process_count=0
    for process_count in $process_counts; do
        if (( process_count > max_process_count )); then
            max_process_count="$process_count"
        fi
    done

    mapfile -t observed_hosts < <(
        "$mpi_run" "${mpi_args[@]}" -n "$max_process_count" hostname | sort -u
    )
    if (( ${#observed_hosts[@]} != max_process_count )); then
        echo "Error: dibutuhkan $max_process_count node berbeda, tetapi hanya" \
             "${#observed_hosts[@]} hostname unik yang terdeteksi." >&2
        exit 1
    fi
    printf 'Node terverifikasi: %s\n' "${observed_hosts[*]}" >&2
else
    mpi_bin="$work_dir/mpi"
    mpic++ "$script_dir/mpi.cpp" -I"$script_dir/include" -o "$mpi_bin" \
        $(pkg-config --cflags --libs opencv4)
fi

g++ "$repo_dir/serial/serial_corrected.cpp" -o "$serial_bin" \
    $(pkg-config --cflags --libs opencv4)

extract_timing() {
    local label="$1"
    local report="$2"
    awk -v label="$label" '$1 == label { print $3; exit }' "$report"
}

printf '%s\n' \
    'case,w,h,k,cR,cI,vW,serial_processing_ms,serial_output_ms,mpi2_processing_ms,mpi2_output_ms,mpi4_processing_ms,mpi4_output_ms,serial_sha256,mpi2_sha256,mpi4_sha256,serial_equals_mpi2,serial_equals_mpi4,mpi2_equals_mpi4' \
    > "$results_file"

cases=(
    'sprint|1024|1024|1000|-0.75|0.1|0.1'
    'resolution|8192|8192|500|1.0|0.0|0.5'
    'abyss|2160|2160|50000|0.0|0.0|0.5'
    'chaos|2160|2160|15000|-0.7436438870371587|0.13182590420531197|0.0000000005'
    'needle|4096|4096|20000|0.275|0.0|0.005'
    'denormal|2160|2160|30000|-0.7436438870371587|0.13182590420531197|0.00000001'
    'universal|8192|8192|20000|-0.088|0.654|0.001'
)

for test_case in "${cases[@]}"; do
    IFS='|' read -r label w h k cR cI vW <<< "$test_case"
    echo "Benchmark: $label" >&2

    case_dir="$artifacts_dir/$label"
    mkdir -p "$case_dir"
    serial_image="$case_dir/serial.jpg"
    serial_report="$case_dir/serial.txt"
    "$serial_bin" "$w" "$h" "$k" "$cR" "$cI" "$vW" \
        "$serial_image" > "$serial_report"

    serial_processing="$(extract_timing Processing "$serial_report")"
    serial_output="$(extract_timing Output "$serial_report")"
    serial_sha="$(sha256sum "$serial_image" | awk '{ print $1 }')"

    mpi2_processing=''
    mpi2_output=''
    mpi4_processing=''
    mpi4_output=''
    mpi2_equals_serial=''
    mpi4_equals_serial=''
    mpi2_sha=''
    mpi4_sha=''

    for process_count in $process_counts; do
        mpi_image="$case_dir/mpi${process_count}.jpg"
        mpi_report="$case_dir/mpi${process_count}.txt"

        "$mpi_run" "${mpi_args[@]}" -n "$process_count" "$mpi_bin" \
            "$w" "$h" "$k" "$cR" "$cI" "$vW" "$mpi_image" \
            > "$mpi_report"

        processing="$(extract_timing Processing "$mpi_report")"
        output="$(extract_timing Output "$mpi_report")"
        checksum="$(sha256sum "$mpi_image" | awk '{ print $1 }')"

        if [[ "$process_count" == '2' ]]; then
            mpi2_processing="$processing"
            mpi2_output="$output"
            mpi2_sha="$checksum"
            [[ "$checksum" == "$serial_sha" ]] && mpi2_equals_serial='yes' || mpi2_equals_serial='no'
        elif [[ "$process_count" == '4' ]]; then
            mpi4_processing="$processing"
            mpi4_output="$output"
            mpi4_sha="$checksum"
            [[ "$checksum" == "$serial_sha" ]] && mpi4_equals_serial='yes' || mpi4_equals_serial='no'
        fi
    done

    same='not-tested'
    if [[ -n "$mpi2_sha" && -n "$mpi4_sha" ]]; then
        if [[ "$mpi2_sha" == "$mpi4_sha" ]]; then
            same='yes'
        else
            same='no'
        fi
    fi

    printf '%s\n' \
        "$label,$w,$h,$k,$cR,$cI,$vW,$serial_processing,$serial_output,$mpi2_processing,$mpi2_output,$mpi4_processing,$mpi4_output,$serial_sha,$mpi2_sha,$mpi4_sha,$mpi2_equals_serial,$mpi4_equals_serial,$same" \
        >> "$results_file"
done

echo "Hasil tersimpan di $results_file" >&2
