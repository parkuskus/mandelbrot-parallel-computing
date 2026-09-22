#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"

image_name='tucil1-mpi:local'
network_name='tucil1-mpi-net'
nodes=(mpi-node1 mpi-node2 mpi-node3 mpi-node4)

require_docker() {
    command -v docker >/dev/null 2>&1 || {
        echo 'Error: docker tidak ditemukan.' >&2
        exit 1
    }
    docker info >/dev/null
}

build_image() {
    docker build --network host -t "$image_name" "$script_dir/docker"
}

remove_cluster() {
    for node in "${nodes[@]}"; do
        if docker container inspect "$node" >/dev/null 2>&1; then
            docker container rm --force "$node" >/dev/null
        fi
    done
    if docker network inspect "$network_name" >/dev/null 2>&1; then
        docker network rm "$network_name" >/dev/null
    fi
}

start_cluster() {
    remove_cluster
    docker network create \
        --driver bridge \
        --subnet 172.28.0.0/24 \
        "$network_name" >/dev/null

    for index in "${!nodes[@]}"; do
        node="${nodes[$index]}"
        cpu="$index"
        ip="172.28.0.$((index + 11))"
        docker run --detach \
            --name "$node" \
            --hostname "$node" \
            --network "$network_name" \
            --ip "$ip" \
            --cpus 1 \
            --cpuset-cpus "$cpu" \
            --memory 4g \
            --memory-swap 4g \
            --volume "$repo_dir:/workspace" \
            "$image_name" >/dev/null
    done

    for attempt in $(seq 1 30); do
        if docker exec --user mpi mpi-node1 \
            ssh -o BatchMode=yes mpi@mpi-node4 hostname >/dev/null 2>&1; then
            break
        fi
        if [[ "$attempt" == '30' ]]; then
            echo 'Error: SSH antarnode tidak siap.' >&2
            exit 1
        fi
        sleep 1
    done

    echo 'Cluster aktif:'
    docker ps --filter "network=$network_name" \
        --format '  {{.Names}} {{.Status}}'
}

verify_cluster() {
    docker exec --user mpi --workdir /workspace/open_mpi mpi-node1 \
        mpirun \
            --hostfile /workspace/open_mpi/docker/hostfile \
            --map-by ppr:1:node \
            --bind-to none \
            -n 4 hostname | sort -u
}

run_benchmark() {
    docker exec --user mpi --workdir /workspace/open_mpi mpi-node1 \
        env \
        HOSTFILE=/workspace/open_mpi/docker/hostfile \
        ARTIFACTS_DIR=/workspace/open_mpi/output/docker \
        ./benchmark.sh /workspace/open_mpi/output/benchmark-results-docker.csv
}

require_docker

case "${1:-}" in
    build)
        build_image
        ;;
    up)
        start_cluster
        verify_cluster
        ;;
    benchmark)
        build_image
        start_cluster
        verify_cluster
        run_benchmark
        ;;
    down)
        remove_cluster
        ;;
    *)
        echo "Usage: $0 {build|up|benchmark|down}" >&2
        exit 1
        ;;
esac
