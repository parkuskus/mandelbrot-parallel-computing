#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$script_dir"

host_args=()
if [[ -n "${HOSTFILE:-}" ]]; then
    [[ -f "$HOSTFILE" ]] || {
        echo "Error: hostfile '$HOSTFILE' tidak ditemukan." >&2
        exit 1
    }
    host_args=(
        --hostfile "$HOSTFILE"
        --map-by ppr:1:node
        --bind-to none
    )
fi

mpi_bin="$script_dir/mpi"

echo '== Repository status =='
git status --short
git log --oneline -5

echo '== Compile =='
make
mkdir -p output/demo

if [[ -n "${HOSTFILE:-}" ]]; then
    mapfile -t observed_hosts < <(
        mpirun "${host_args[@]}" -n 4 hostname | sort -u
    )
    if (( ${#observed_hosts[@]} != 4 )); then
        echo "Error: demo membutuhkan 4 node berbeda; terdeteksi" \
             "${#observed_hosts[@]}." >&2
        exit 1
    fi
    printf 'Node terverifikasi: %s\n' "${observed_hosts[*]}"
fi

echo '== Sprint, 2 processes =='
mpirun "${host_args[@]}" -n 2 "$mpi_bin" \
    1024 1024 1000 -0.75 0.1 0.1 \
    output/demo/sprint-n2.jpg | tee output/demo/sprint-n2.txt

echo '== Chaos, 4 processes =='
mpirun "${host_args[@]}" -n 4 "$mpi_bin" \
    2160 2160 15000 -0.7436438870371587 0.13182590420531197 \
    0.0000000005 output/demo/chaos-n4.jpg | tee output/demo/chaos-n4.txt
