# IF3130 Parallel Mandelbrot Set Plotting

## Overview

A Mandelbrot Set plotting program parallelized with several approaches: OpenMP, Open MPI, AVX2 SIMD, and CUDA. Each program takes the image size, iteration limit, viewport center, and viewport width, then writes a JPG image from the escape-time computation. Every implementation is compared with the serial baseline on the same seven official test cases. This repository contains the source code, benchmark scripts, benchmark results, and a report for each approach.

## Features

- Serial baselines: `serial.cpp` (original viewport mapping) and `serial_corrected.cpp` (revised mapping, used for all comparisons).
- OpenMP shared-memory parallelism over image rows, with configurable thread count and schedule.
- Open MPI distributed-memory parallelism with row distribution across processes, including a Docker cluster helper.
- AVX2 data parallelism that iterates four pixels per 256-bit register inside a single thread.
- CUDA GPU kernel with host/device transfer included in the measured processing time.
- Early exit for points inside the main cardioid and the period-2 bulb.
- Smoothed escape-time coloring with a moss-green palette.
- Benchmark scripts that record `Processing` and `Output` times, plus CSV results and sample images.
- A report for each approach with theory, implementation, correctness, speedup, and discussion.

## Project Structure

```text
serial/                 Serial baselines (original and corrected viewport mapping)
open_mp/                OpenMP implementation, benchmark, Docker helper, and report
open_mpi/               Open MPI implementation, cluster helper, benchmark, and report
avx2/                   AVX2 implementation, benchmark, and report
cuda/                   CUDA implementation, benchmark, release check, and report
test_cases/             Official test case parameters and example images
  TESTCASE.MD
  examples/
README.md               Repository summary
```

## Dependencies & Prerequisites

- Linux or WSL2. Docker is optional and is used by the OpenMP and Open MPI helpers.
- `g++`, `make`, and `pkg-config`.
- OpenCV 4 development files (`libopencv-dev`).
- OpenMP support in GCC (`-fopenmp`) for `open_mp/`.
- Open MPI (`openmpi-bin`, `libopenmpi-dev`) for `open_mpi/`.
- A CPU with AVX2 support for `avx2/`. Check with `grep -o -m1 -w avx2 /proc/cpuinfo`.
- An NVIDIA GPU, driver, and CUDA Toolkit (`nvcc`) for `cuda/`.

On Ubuntu or Debian:

```sh
sudo apt-get update
sudo apt-get install build-essential pkg-config libopencv-dev openmpi-bin libopenmpi-dev
```

## How to Run

All programs use the same seven arguments, defined in [test_cases/TESTCASE.MD](test_cases/TESTCASE.MD).

```sh
<program> <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>
```

Serial baseline:

```sh
g++ serial/serial_corrected.cpp -o serial_corrected `pkg-config --cflags --libs opencv4`
./serial_corrected 1024 1024 1000 -0.75 0.1 0.1 out.jpg > out.txt
```

OpenMP:

```sh
cd open_mp
g++ mp.cpp -fopenmp -o mp $(pkg-config --cflags --libs opencv4)
OMP_NUM_THREADS=4 ./mp 1024 1024 1000 -0.75 0.1 0.1 out.jpg > out.txt
```

Open MPI:

```sh
cd open_mpi
make
mpirun -n 4 ./mpi 1024 1024 1000 -0.75 0.1 0.1 out.jpg > out.txt
```

AVX2:

```sh
cd avx2
g++ -O2 -mavx2 avx2.cpp -o avx2 `pkg-config --cflags --libs opencv4`
./avx2 1024 1024 1000 -0.75 0.1 0.1 out.jpg > out.txt
```

CUDA:

```sh
cd cuda
nvcc cuda.cu -o cuda `pkg-config --cflags --libs opencv4`
./cuda 1024 1024 1000 -0.75 0.1 0.1 out.jpg > out.txt
```

Each approach folder also has a `demo.sh` and a benchmark script. See its `README.md` for the full report, benchmark options, and results.

## Contributor

| Name | Student ID |
|---|---:|
| Jason Edward Salim | 13524034 |
| Muhammad Aufar Rizqi Kusuma | 13524061 |
| Bryan Pratama Putra Hendra | 13524067 |
| Michael James Liman | 13524106 |
</Content>
