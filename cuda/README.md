# Parallelization Report - Mandelbrot Set Plotting with CUDA

## Team Information

- **Team ID:** 3
- **Class:** IF3130 Sistem Paralel dan Terdistribusi

### Members

| Nama | NIM |
| --- | --- |
| Muhammad Aufar Rizqi Kusuma | 13524061 |
| Jason Edward Salim | 13524034 |
| Bryan Pratama Putra Hendra | 13524067 |
| Michael James Liman | 13524106 |

## List of Contents

1. [Introduction](#1-introduction)
2. [Theory - Parallelizable Operations](#2-theory---parallelizable-operations)
3. [Code Changes and Implementation](#3-code-changes-and-implementation)
4. [Results and Evaluation](#4-results-and-evaluation)
5. [Discussion](#5-discussion)
6. [Conclusion](#6-conclusion)
7. [Additional Notes](#7-additional-notes)
8. [References](#8-references)
9. [How to Run](#9-how-to-run)

## 1. Introduction

Tugas kecil ini memparalelkan Mandelbrot Set Plotting menggunakan CUDA. Program
menerima ukuran citra, batas iterasi, pusat viewport, dan lebar viewport, lalu
menghasilkan citra JPG dari escape-time setiap piksel. Titik yang berada di
dalam cardioid utama atau period-2 bulb langsung dianggap interior. Titik lain
diiterasi dengan `z = z^2 + c`; titik yang escape diwarnai menggunakan smoothing
dan palet hijau lumut, sedangkan titik interior berwarna hitam.

Tujuan implementasi adalah memindahkan perhitungan piksel yang dominan ke GPU
tanpa mengubah hasil serial. Waktu yang dibandingkan adalah `Processing`, yaitu
alokasi citra host dan device, kernel, sinkronisasi, pemindahan hasil device ke
host, serta pelepasan device buffer. `Output` hanya mencakup `cv::imwrite` dan
tidak dimasukkan ke perhitungan speedup.

Implementasi CUDA menggunakan baseline `serial/serial_corrected.cpp`. Baseline
ini mengikuti revisi pemetaan viewport: `vH = vW * h / w` dan koordinat
imajiner memakai `cI + vH/2`, bukan `cI + vW/2` dari baseline lama.

## 2. Theory - Parallelizable Operations

### 2.1 Satu thread untuk satu piksel

Orbit Mandelbrot pada piksel `(x, y)` hanya bergantung pada koordinat kompleks
piksel tersebut. Tidak ada piksel yang membaca hasil piksel lain, sehingga
seluruh piksel dapat dihitung secara independen. Implementasi memetakan satu
CUDA thread ke satu piksel dan memakai grid dua dimensi agar pemetaan thread ke
koordinat citra mudah diaudit.

Konfigurasi final adalah block `16 x 16`, atau 256 thread per block. Grid memakai
ceiling division pada kedua dimensi, sehingga ukuran citra tidak perlu habis
dibagi 16. Thread pada block tepi memeriksa `x >= w || y >= h` sebelum mengakses
buffer. Untuk test case besar, jumlah block jauh lebih banyak daripada jumlah
streaming multiprocessor sehingga scheduler GPU memiliki cukup pekerjaan untuk
mengisi perangkat.

### 2.2 Akses memori dan bagian host

Setiap thread menulis tiga byte BGR pada indeks linear
`((size_t)y * w + x) * 3`. Thread dengan nilai `x` bertetangga menulis alamat
berdekatan. Tidak diperlukan shared memory, atomic, lock, komunikasi
antar-thread, maupun reduction karena tidak ada data yang dipakai bersama.

Host tetap bertanggung jawab atas parsing argumen, alokasi `Image`, alokasi
device, kernel launch, sinkronisasi, copy device-to-host, dan `saveJPG`. Encoder
OpenCV tidak diparalelkan oleh kernel CUDA dan waktunya dilaporkan terpisah.

### 2.3 Divergensi dan presisi

Jumlah iterasi berbeda untuk setiap piksel. Thread dalam satu warp dapat selesai
pada iterasi yang berbeda, sehingga thread yang telah selesai harus menunggu
thread terlama dalam warp. Warp divergence ini paling terlihat di batas
Mandelbrot dan pada viewport dengan orbit panjang.

Seluruh koordinat dan iterasi memakai `double`, sama dengan serial. `float`
tidak dipakai karena test case `chaos` dan `denormal` memiliki viewport sangat
kecil. Device code juga menggunakan operasi round-to-nearest eksplisit pada
rangkaian perkalian dan penjumlahan utama agar kontraksi FMA tidak menggeser
hasil dibandingkan baseline CPU.

## 3. Code Changes and Implementation

### 3.1 Struktur implementasi

```text
cuda/
  cuda.cu                    # CLI, device management, timing, dan stdout
  include/image.h            # Image, alokasi aman, dan cv::imwrite
  include/palette.cuh        # palet serta helper floating-point host/device
  include/mandelbrot.cuh     # computePixelCuda dan kernel CUDA
  Makefile                   # build, run, benchmark, dan clean
  benchmark-cuda.sh          # benchmark dan correctness tujuh case
  demo.sh                    # smoke test dan dua case resmi untuk demo
  verify-release.sh          # validasi CSV, README, dan artefak sebelum tag
  output/                    # CSV final; JPG/log benchmark tidak di-commit
```

Folder `cuda` mandiri dan dapat dikompilasi dari dalam folder tersebut dengan
perintah literal pada spesifikasi.

### 3.2 Perubahan dari serial

Versi serial mengunjungi semua piksel melalui nested loop:

```cpp
for (int y = 0; y < h; ++y) {
    for (int x = 0; x < w; ++x) {
        // hitung orbit, smoothing, palet, lalu tulis BGR
    }
}
```

Versi CUDA menggantinya dengan kernel dua dimensi:

```cpp
__global__ void mandelbrotKernel(unsigned char* out, int w, int h, int k,
                                 double cR, double cI, double vW) {
    const size_t x = static_cast<size_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    const size_t y = static_cast<size_t>(blockIdx.y) * blockDim.y + threadIdx.y;
    if (x >= static_cast<size_t>(w) || y >= static_cast<size_t>(h)) return;
    computePixelCuda(out, static_cast<int>(x), static_cast<int>(y),
                     w, h, k, cR, cI, vW);
}
```

Host meluncurkan kernel sebagai berikut:

```cpp
const dim3 block(16, 16);
const dim3 grid((w + block.x - 1) / block.x,
                (h + block.y - 1) / block.y);
mandelbrotKernel<<<grid, block>>>(deviceBuf, w, h, k, cR, cI, vW);
```

### 3.3 Device memory dan error handling

Host membuat buffer GPU sebesar `w * h * 3` byte dengan `cudaMalloc`. Tidak ada
copy host-to-device karena citra dibangkitkan sepenuhnya dari parameter skalar.
Setelah kernel selesai, `cudaDeviceSynchronize` memastikan seluruh pekerjaan GPU
selesai sebelum timing dihentikan. Hasil dipindahkan dengan
`cudaMemcpyDeviceToHost`, lalu device buffer dilepas.

Setiap operasi CUDA penting diperiksa melalui `checkCuda`. Launch error diperiksa
dengan `cudaGetLastError`, error eksekusi asynchronous ditangkap oleh
`cudaDeviceSynchronize`, dan program keluar nonzero dengan pesan yang jelas jika
tidak ada GPU atau operasi runtime gagal. Program tidak memiliki fallback CPU
tersembunyi.

### 3.4 Timing

Metrik utama didefinisikan sebagai:

```text
Processing = host image allocation + cudaMalloc + kernel + synchronize
             + device-to-host copy + cudaFree
Output     = cv::imwrite
Speedup    = serial Processing / CUDA Processing
```

Pengukuran kernel-only dengan CUDA event tidak digunakan, sehingga kolom
`cuda_kernel_ms` pada CSV bernilai `na`. Nilai tersebut tidak digunakan untuk
speedup dan tidak boleh ditafsirkan sebagai nol milidetik.

## 4. Results and Evaluation

### 4.1 Metode pengujian

Serial dan CUDA wajib dikompilasi serta dijalankan pada runtime GPU fisik yang
sama. `benchmark-cuda.sh` membangun `serial/serial_corrected.cpp` dan `cuda.cu`
tanpa flag optimisasi `-O*`, menjalankan tujuh test case resmi, lalu membandingkan
SHA-256 JPG. Script berhenti nonzero pada build failure, runtime failure, waktu
yang tidak dapat dibaca, gambar kosong, atau hash yang berbeda. CSV baru
dipublikasikan setelah seluruh case terpilih lulus.

Benchmark final dijalankan pada satu sesi Google Colab yang sama untuk serial
dan CUDA. Setiap case dijalankan tiga kali. Baris ringkasan memilih run dengan
median `Processing` secara terpisah untuk serial dan CUDA; nilai `Output` dan
hash berasal dari run terpilih yang sama. Seluruh data 21 pasangan tersimpan di
`output/benchmark-results-runs.csv`.

| Metadata | Nilai |
| --- | --- |
| Waktu pengukuran | 12 Oktober 2026, 02.59 UTC / 09.59 WIB |
| Platform | Google Colab, GPU runtime |
| GPU | NVIDIA Tesla T4, 15360 MiB |
| Compute capability | 7.5 |
| Driver NVIDIA | 580.82.07 |
| CUDA Toolkit / nvcc | 13.0 / V13.0.88 |
| Compiler host | g++ 13.3.0 |
| OpenCV | 4.6.0 |
| CPU runtime | 2 vCPU, Intel Xeon @ 2.00 GHz |
| RAM runtime | 12 GiB, tanpa swap |
| Block CUDA | 16 x 16 (256 thread) |
| Pengulangan | 3 run per case |
| Optimisasi `-O*` | Tidak digunakan |

Runtime Colab saat pengukuran menyediakan CUDA 13.0. Versi aktual ini dicatat
apa adanya; setup tidak mengganti toolchain bawaan dengan versi CUDA lama.

### 4.2 Correctness dan performa final

Hasil final disimpan di `output/benchmark-results.csv`, sedangkan seluruh run
disimpan di `output/benchmark-results-runs.csv`. Pengukuran menggunakan GPU
Tesla T4 dan block `16 x 16`. Kolom `cuda_kernel_ms` bernilai `na` karena
kernel-only timing tidak diukur; speedup memakai keseluruhan `Processing`.

| Case | Ukuran, k | Serial Processing (ms) | Serial Output (ms) | CUDA Processing (ms) | CUDA Output (ms) | Speedup | SHA-256 sama |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| sprint | 1024 x 1024, 1000 | 773 | 7 | 26 | 6 | 29.73x | yes |
| resolution | 8192 x 8192, 500 | 12638 | 420 | 426 | 262 | 29.67x | yes |
| abyss | 2160 x 2160, 50000 | 133472 | 36 | 1815 | 21 | 73.54x | yes |
| chaos | 2160 x 2160, 15000 | 40596 | 31 | 592 | 38 | 68.57x | yes |
| needle | 4096 x 4096, 20000 | 72230 | 71 | 1104 | 75 | 65.43x | yes |
| denormal | 2160 x 2160, 30000 | 37862 | 22 | 517 | 21 | 73.23x | yes |
| universal | 8192 x 8192, 20000 | 99380 | 323 | 2117 | 315 | 46.94x | yes |

Ketujuh nilai `equals_serial` adalah `yes`, yang berarti hash JPG CUDA sama
dengan hash JPG serial untuk seluruh test case. Kecocokan juga terjadi pada
seluruh 21 pasangan di CSV per-run, bukan hanya tujuh baris median. Seluruh case
lebih cepat pada CUDA. Speedup minimum adalah 29.67x pada `resolution`, maksimum
73.54x pada `abyss`, dan geometric mean ketujuh speedup adalah 51.80x. Jika
seluruh waktu Processing median dijumlahkan, serial membutuhkan 396951 ms dan
CUDA 6597 ms, atau rasio agregat 60.17x. Output tidak dimasukkan ke perhitungan
tersebut.

### 4.3 Efisiensi CUDA

Rumus efisiensi MPI/OpenMP, yaitu `speedup / jumlah proses atau thread`, tidak
diterapkan pada GPU karena CUDA cores, warp scheduler, occupancy, dan throughput
double tidak ekuivalen dengan worker CPU independen. Laporan ini hanya memakai
speedup end-to-end pada bagian Processing. Occupancy tidak dilaporkan sebagai
angka karena belum diukur dengan profiler.

## 5. Discussion

CUDA efektif untuk workload ini karena tersedia jutaan piksel independen. Semua
case memperoleh speedup setidaknya 29.67x. Bahkan `sprint`, case dengan citra
paling kecil, mencapai 29.73x; artinya biaya `cudaMalloc`, kernel launch,
sinkronisasi, dan transfer hasil sudah tertutup oleh pekerjaan komputasinya.

Performa bukan hanya fungsi jumlah piksel. `resolution` memiliki sekitar 67 juta
piksel tetapi batas iterasinya hanya 500 dan banyak orbit cepat escape. Case ini
memiliki speedup terendah, 29.67x, karena pekerjaan per thread relatif pendek
dibanding biaya tetap CUDA. `abyss` memiliki batas 50000 iterasi dan menghasilkan
speedup tertinggi, 73.54x, disusul `denormal` 73.23x dan `chaos` 68.57x. Beban
komputasi yang lebih besar memberi GPU lebih banyak kesempatan menutup overhead,
meskipun warp divergence tetap terjadi di batas fraktal.

`needle` mencapai 65.43x dan `universal` mencapai 46.94x. Perbedaan ini konsisten
dengan jumlah orbit aktif dan distribusi panjang iterasi yang berbeda pada tiap
viewport. `chaos` dan `denormal` tetap memakai `double`; hasil hash yang cocok
menunjukkan speedup tidak diperoleh dengan mengorbankan presisi keluaran.

Waktu Output tidak menunjukkan pola speedup komputasi karena encoding JPG tetap
berjalan pada host. Pada `resolution`, CUDA Processing hanya 426 ms sementara
Output masih 262 ms. Pada `universal`, Processing 2117 ms dan Output 315 ms.
Hasil ini menegaskan alasan laporan memisahkan Processing dari Output.

Buffer output ditulis sekali secara linear dan berukuran tiga byte per piksel.
Shared memory tidak memberi reuse karena hasil satu piksel tidak dipakai piksel
lain. Optimisasi lanjutan yang lebih relevan adalah mempertahankan alokasi device
untuk banyak render, mengukur beberapa bentuk block, atau memisahkan benchmark
kernel-only. Mixed precision berpotensi lebih cepat tetapi berisiko mengubah
hasil pada viewport sempit dan bukan bagian hasil final.

## 6. Conclusion

Implementasi membagi perhitungan Mandelbrot menjadi satu CUDA thread per piksel
dengan block `16 x 16`, buffer device linear, presisi `double`, sinkronisasi
eksplisit, serta output OpenCV pada host. Desain ini menghilangkan dependensi
antar-piksel dan menyediakan paralelisme yang cukup untuk memenuhi banyak CUDA
cores. Ketujuh output CUDA identik dengan serial berdasarkan SHA-256 dan seluruh
case memperoleh speedup 29.67x sampai 73.54x. Geometric mean speedup adalah
51.80x, sedangkan rasio total Processing adalah 60.17x. Dengan demikian,
paralelisasi CUDA efektif tanpa mengubah hasil citra. Output JPG tetap menjadi
bagian serial dan dapat menjadi porsi waktu yang terlihat setelah komputasi GPU
dipangkas secara signifikan.

## 7. Additional Notes

- Renderer CUDA tidak menggunakan MPI, OpenMP, AVX2, multiprocessing, dynamic
  parallelism, atau fallback CPU.
- Palet hijau lumut identik dengan baseline yang dipakai kelompok.
- JPG dan log benchmark besar tidak disimpan di Git; CSV ringkas tetap disimpan.
- Citra 8192 x 8192 membutuhkan 192 MiB (sekitar 201 MB) buffer mentah,
  sehingga benchmark harus dijalankan pada runtime dengan memori host dan device
  yang cukup.
- Demo menggunakan dua case resmi yang sama untuk serial dan CUDA, menampilkan
  hash, waktu Processing/Output, speedup, kernel, dan konfigurasi launch.

## 8. References

- NVIDIA. *CUDA C++ Programming Guide*.
  <https://docs.nvidia.com/cuda/cuda-c-programming-guide/>
- NVIDIA. *CUDA Runtime API*.
  <https://docs.nvidia.com/cuda/cuda-runtime-api/>
- OpenCV. *Image file reading and writing* (`cv::imwrite`).
  <https://docs.opencv.org/4.x/d4/da8/group__imgcodecs.html>
- Spesifikasi Tugas Kecil IF3130 Sistem Paralel dan Terdistribusi 2026.
- `serial/serial_corrected.cpp` dan `test_cases/TESTCASE.MD` pada repository ini.

## 9. How to Run

### 9.1 Prasyarat

- NVIDIA GPU dan driver aktif.
- CUDA Toolkit dengan `nvcc`.
- `g++`, OpenCV 4 development package, dan `pkg-config`.
- Bash, `awk`, serta `sha256sum` atau `shasum` untuk benchmark.

Pada Google Colab, pilih GPU runtime. Revisi setup spesifikasi memakai:

```python
%pip install -q nvcc4jupyter
%load_ext nvcc4jupyter
```

Jika OpenCV development package belum tersedia:

```sh
apt-get update -qq
apt-get install -y libopencv-dev pkg-config
```

### 9.2 Build dan run literal

Dari folder `cuda`:

```sh
nvcc cuda.cu -o cuda `pkg-config --cflags --libs opencv4`
./cuda 1024 1024 1000 -0.75 0.1 0.1 output.jpg > output.txt
```

Alternatif dengan Makefile:

```sh
make
make run
```

Makefile memakai `--fmad=false`, bukan flag optimisasi `-O*`.

### 9.3 Benchmark

Dari root repository:

```sh
CASES="sprint chaos" RUNS=1 bash cuda/benchmark-cuda.sh
RUNS=1 bash cuda/benchmark-cuda.sh
RUNS=3 bash cuda/benchmark-cuda.sh
```

Perintah pertama adalah smoke test, perintah kedua mengamankan satu run lengkap,
dan perintah ketiga menghasilkan median tiga run bila waktu memungkinkan. Jangan
menggabungkan CSV dari runtime atau jenis GPU berbeda.

Setelah tabel README diisi dari CSV final, jalankan audit rilis:

```sh
bash cuda/verify-release.sh
```

Audit ini menolak CSV yang tidak lengkap, hash yang berbeda, metadata GPU yang
kosong, konfigurasi block selain `16 x 16`, README yang masih mengandung penanda
hasil pending, atau biner/JPG benchmark yang tidak sengaja terlacak Git.

### 9.4 Demo

```sh
bash cuda/demo.sh
```

Script menampilkan status dan log Git, metadata GPU, kompilasi literal, smoke
test batas grid, dua test case resmi, perbandingan hash/waktu, source kernel, dan
konfigurasi launch.
