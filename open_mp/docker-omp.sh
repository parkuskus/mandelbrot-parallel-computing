#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$script_dir/.." && pwd)"
image_name="tucil2-mp"
case "${1:-}" in
build)
docker build --network host -t "$image_name" "$repo_dir/open_mpi/docker"
;;
shell)
docker run --rm -it --cpus 4 --cpuset-cpus 0-3 --memory 4g --memory-swap 4g --volume "$repo_dir:/workspace" --workdir //workspace/open_mp -e OMP_PROC_BIND=close -e OMP_PLACES=cores "$image_name" bash
;;
benchmark)
shift
docker run --rm --cpus 4 --cpuset-cpus 0-3 --memory 4g --memory-swap 4g --volume "$repo_dir:/workspace" --workdir //workspace/open_mp -e OMP_PROC_BIND=close -e OMP_PLACES=cores -e THREAD_COUNTS="${THREAD_COUNTS:-1 2 4 8}" -e CASES="${CASES:-sprint resolution abyss chaos needle denormal universal}" -e ARTIFACTS_DIR="${ARTIFACTS_DIR:-//workspace/open_mp/output/benchmark}" ${OMP_SCHEDULE:+-e OMP_SCHEDULE=${OMP_SCHEDULE}} "$image_name" ./benchmark-omp.sh "$@"
;;
*)
echo "Usage: $0 {build|shell|benchmark}" >&2
exit 1
;;
esac
