# Parallelization Report - Mandelbrot Set Plotting with OpenMP

## Team Information

### Members

| Nama                        | NIM      |
| --------------------------- | -------- |
| Muhammad Aufar Rizqi Kusuma | 13524061 |
| Jason Edward Salim          | 13524034 |
| Bryan Pratama Putra Hendra  | 13524067 |
| Michael James Liman         | 13524106 |

## List of Contents

- [Parallelization Report - Mandelbrot Set Plotting with OpenMP](#parallelization-report---mandelbrot-set-plotting-with-openmp)
  - [Team Information](#team-information)
    - [Members](#members)
  - [List of Contents](#list-of-contents)
  - [1. Introduction](#1-introduction)
  - [2. Theory - Parallelizable Operations](#2-theory---parallelizable-operations)
  - [3. Code Changes and Implementation](#3-code-changes-and-implementation)
    - [3.1 Parallelization Strategy](#31-parallelization-strategy)
    - [3.2 Code Modifications](#32-code-modifications)
  - [4. Results and Evaluation](#4-results-and-evaluation)
    - [4.1 Correctness](#41-correctness)
    - [4.2 Performance Comparison](#42-performance-comparison)
      - [Serial Version](#serial-version)
      - [Parallel Version (OpenMP)](#parallel-version-openmp)
    - [4.3 Speedup and Efficiency](#43-speedup-and-efficiency)
  - [5. Discussion](#5-discussion)
  - [6. Conclusion](#6-conclusion)
  - [7. Additional Notes](#7-additional-notes)
  - [8. References](#8-references)
  - [9. How to Run](#9-how-to-run)

## 1. Introduction

Tugas ini memparalelkan program Mandelbrot Set Plotting memakai OpenMP dengan model memori bersama. Program serial menerima lebar, tinggi, batas iterasi, titik tengah, dan lebar tampilan, lalu menghasilkan citra JPG dari perhitungan escape time. Setiap piksel dipetakan ke satu bilangan kompleks lalu diiterasi sampai kabur atau sampai batas iterasi tercapai. Piksel yang kabar lebih dulu diwarnai lewat perataan dan palet hijau lumut, sedangkan piksel yang tidak pernah kabur menjadi hitam. Pemeriksaan cardioid utama dan period-2 bulb dilewati di awal supaya titik interior tidak perlu diiterasi.

Tujuan paralelisasi adalah menekan waktu Processing tanpa mengubah satu byte pun keluarannya. Seluruh eksperimen memakai 7 test case resmi dari folder test_cases dan berjalan di satu container Docker dengan 4 CPU supaya hasilnya bisa diulang.

## 2. Theory - Parallelizable Operations

Setiap piksel Mandelbrot independen penuh terhadap piksel lain. Nilai iterasi piksel (x, y) hanya bergantung pada koordinat kompleksnya sendiri, sehingga tidak ada dependensi antarbaris dan tidak ada urutan komputasi yang wajib dijaga. Sifat ini membuat loop baris menjadi kandidat alami untuk work sharing antar thread.

Fungsi `saveJPG` tidak diparalelkan. Fungsinya hanya memanggil encoder JPEG satu kali dan porsinya kecil dibanding komputasi, kecuali pada citra terbesar. Pembagian waktu Processing dan Output yang terpisah di stdout membuat perbandingan speedup tetap adil.

Karena tiap thread menulis ke baris yang berbeda di buffer yang sama, tidak ada dua thread yang menulis ke alamat yang sama. Akibatnya program tidak membutuhkan critical, atomic, atau reduction. Hasilnya deterministik untuk jumlah thread dan jenis schedule apa pun.

OpenMP membagi iterasi loop lewat klausa schedule. Varian static membagi di awal dengan biaya rendah. Varian dynamic dan guided membagi saat program berjalan dengan biaya sedikit lebih tinggi tetapi tahan terhadap beban timpang. Program ini memakai schedule(runtime) supaya pilihan schedule bisa diganti lewat environment tanpa kompilasi ulang.

## 3. Code Changes and Implementation

### 3.1 Parallelization Strategy

Loop baris pada fungsi Mandelbrot dibungkus satu parallel region. Runtime OpenMP membagi nilai y ke thread yang tersedia dan tiap thread memanggil computeRow untuk barisnya masing-masing. Jumlah thread diatur dari luar lewat OMP_NUM_THREADS dan jumlah yang benar-benar dipakai dibaca dari dalam region memakai omp_get_num_threads. Nilai default saat OMP_SCHEDULE tidak diisi adalah static dengan chunk 1, yaitu pembagian baris round robin. Alokasi citra dan pemanggilan saveJPG tetap di luar region paralel. Pengukuran waktu memakai chrono dan dipisah menjadi Processing dan Output persis seperti program serial.

### 3.2 Code Modifications

**Before (serial version)**

```cpp
for (int y = 0; y < h; ++y)
    computeRow(y, w, h, k, cR, cI, vW, buf);
```

**After (parallel version with OpenMP)**

```cpp
#pragma omp parallel default(none) shared(buf, w, h, k, cR, cI, vW, threadsInRegion)
{
#pragma omp single
{
threadsInRegion = omp_get_num_threads();
}
#pragma omp for schedule(runtime)
for (int y = 0; y < h; ++y)
    computeRow(y, w, h, k, cR, cI, vW, buf);
}
```

**Explanation of changes**

- Pragma parallel for membagi loop y ke semua thread. Variabel y menjadi private otomatis karena ia variabel loop, sedangkan seluruh parameter lain hanya dibaca.
- Klausa default(none) memaksa semua sharing variabel dinyatakan eksplisit sehingga tidak ada state bersama yang tersembunyi.
- Blok single membaca jumlah thread nyata dari dalam region. Nilai dari luar region bisa berbeda sehingga tidak dipakai.
- Isi computeRow disalin verbatim dari serial termasuk rumus pemetaannya, sehingga citra paralel identik secara byte dengan citra serial. Fungsi ini tidak memanggil OpenMP sama sekali sehingga aman dipanggil thread mana pun.

## 4. Results and Evaluation

Lingkungan ukur adalah container dari image tucil2-mp dengan 4 CPU yang di-pin ke cpu 0 sampai 3, memori 4 GB, OMP_PROC_BIND diisi close, dan OMP_PLACES diisi cores. Host memakai AMD Ryzen 7 5800H dengan 8 core fisik dan 16 thread logis serta RAM 16 GB. Setiap sel pada tabel berikut memakai waktu Processing dalam milidetik.

### 4.1 Correctness

Kebenaran diverifikasi dengan sha256 antara JPG serial dan JPG paralel pada thread 1, 2, 4, dan 8 untuk ketujuh case. Seluruh 28 perbandingan cocok penuh tanpa satu byte pun berbeda. Hash lengkap tersimpan di open_mp/output/benchmark-results.csv beserta artefak JPG tiap case di open_mp/output/benchmark. Hasil ini sesuai ekspektasi karena tidak ada operasi floating point yang urutannya berubah antar thread.

| Case       | T1  | T2  | T4  | T8  |
| ---------- | --- | --- | --- | --- |
| sprint     | yes | yes | yes | yes |
| resolution | yes | yes | yes | yes |
| abyss      | yes | yes | yes | yes |
| chaos      | yes | yes | yes | yes |
| needle     | yes | yes | yes | yes |
| denormal   | yes | yes | yes | yes |
| universal  | yes | yes | yes | yes |

### 4.2 Performance Comparison

#### Serial Version

| Case       | Parameters (w x h, k) | Processing Time (ms) | Output Time (ms) |
| ---------- | --------------------- | -------------------- | ---------------- |
| sprint     | 1024 x 1024, 1000     | 640                  | 49               |
| resolution | 8192 x 8192, 500      | 9058                 | 273              |
| abyss      | 2160 x 2160, 50000    | 121586               | 45               |
| chaos      | 2160 x 2160, 15000    | 36429                | 36               |
| needle     | 4096 x 4096, 20000    | 69261                | 242              |
| denormal   | 2160 x 2160, 30000    | 35273                | 51               |
| universal  | 8192 x 8192, 20000    | 90471                | 1091             |

#### Parallel Version (OpenMP)

| Case       | T1 Processing (ms) | T2 Processing (ms) | T4 Processing (ms) | T8 Processing (ms) |
| ---------- | ------------------ | ------------------ | ------------------ | ------------------ |
| sprint     | 5005               | 305                | 166                | 173                |
| resolution | 7290               | 4106               | 2277               | 2156               |
| abyss      | 124454             | 62722              | 34205              | 34490              |
| chaos      | 37098              | 19968              | 9906               | 9751               |
| needle     | 65898              | 32962              | 16763              | 19832              |
| denormal   | 34319              | 16057              | 11607              | 8969               |
| universal  | 84258              | 45669              | 25374              | 22639              |

Waktu Output versi paralel berada di rentang yang sama dengan versi serial untuk tiap case, misalnya 18 sampai 22 ms pada sprint dan sekitar 900 sampai 1000 ms pada universal. Ini wajar karena saveJPG berjalan single thread di kedua versi.

### 4.3 Speedup and Efficiency

Speedup sama dengan waktu Processing serial dibagi waktu Processing paralel. Efisiensi sama dengan speedup dibagi jumlah thread. Baseline yang dipakai adalah biner serial, bukan biner paralel dengan 1 thread.

| Case       | S1   | S2   | S4   | S8   | E2   | E4   | E8   |
| ---------- | ---- | ---- | ---- | ---- | ---- | ---- | ---- |
| sprint     | 0.13 | 2.10 | 3.86 | 3.70 | 1.05 | 0.96 | 0.46 |
| resolution | 1.24 | 2.21 | 3.98 | 4.20 | 1.10 | 0.99 | 0.53 |
| abyss      | 0.98 | 1.94 | 3.55 | 3.52 | 0.97 | 0.89 | 0.44 |
| chaos      | 0.98 | 1.82 | 3.68 | 3.74 | 0.91 | 0.92 | 0.47 |
| needle     | 1.05 | 2.10 | 4.13 | 3.49 | 1.05 | 1.03 | 0.44 |
| denormal   | 1.03 | 2.20 | 3.04 | 3.93 | 1.10 | 0.76 | 0.49 |
| universal  | 1.07 | 1.98 | 3.57 | 4.00 | 0.99 | 0.89 | 0.50 |

## 5. Discussion

Hasil terbaik muncul pada case dengan beban timpang. Abyss dan needle pada Tucil 1 yang hanya mencapai 1.10x dan 1.06x dengan 4 proses MPI kini mencapai 3.55x dan 4.13x dengan 4 thread. Penyebabnya adalah granularity pembagian. MPI memakai blok baris statis sehingga satu proses menanggung hampir seluruh piksel interior yang mahal, sedangkan OpenMP di sini memakai round robin per baris sehingga baris mahal tersebar merata ke semua thread. Perbedaan ini menjadi pembeda utama laporan karena menunjukkan nilai penjadwalan, bukan sekadar kemampuan jalan paralel.

Pada T8 speedup berhenti naik dan efisiensi jatuh ke sekitar 0.5. Penyebabnya adalah container hanya punya 4 CPU sehingga 8 thread saling berebut inti yang sama. Penurunan ini adalah oversubscription dan bukan kegagalan dari proses paralelisasi. Pola needle yang melambat dari T4 ke T8 memperkuat bacaan ini.

Waktu Output stabil di semua konfigurasi dan menegaskan keputusan untuk tidak memparalelkan saveJPG. Satu catatan untuk metode yang diterapkan di sini adalah tiap sel dengan beban komputasi yang berat hanya diukur satu kali karena durasinya panjang, sehingga angka abyss dan universal memuat varians mesin yang tidak dirata-ratakan.

## 6. Conclusion

Paralelisasi OpenMP efektif dan mempercepat seluruh 7 case pada 4 thread dengan speedup 3.04x sampai 4.13x dan efisiensi 0.76 sampai 1.03. Kebenaran terjaga penuh karena 28 citra paralel identik secara byte dengan citra serial. Imbalan kecepatan dibayar dengan biaya fork join yang terlihat jelas pada case kecil dan thread tunggal, plus kebutuhan menjaga mesin tetap idle selama pengukuran.

## 7. Additional Notes

Perbandingan dengan angka Tucil 1 pada 4 worker menunjukkan OpenMP unggul jauh pada case timpang dan setara pada case merata. MPI mencapai 3.10x pada sprint, 4.30x pada resolution, 1.10x pada abyss, 3.73x pada chaos, 1.06x pada needle, 3.79x pada denormal, dan 2.09x pada universal. OpenMP mencapai 3.86x, 3.98x, 3.55x, 3.68x, 4.13x, 3.04x, dan 3.57x pada urutan yang sama. Keunggulan abyss dan needle berasal dari distribusi round robin seperti yang dibahas di atas, sedangkan resolution dan denormal sedikit di bawah MPI kemungkinan karena efek cache pada partisi blok yang lebih besar.

Rencana lanjutan yang murah adalah menjalankan matriks schedule lewat OMP_SCHEDULE tanpa kompilasi ulang untuk varian static, dynamic, dan guided pada abyss. Biner sudah mendukung jalurnya lewat schedule(runtime). Langkah yang lebih besar adalah hibrida MPI tambah OpenMP dengan MPI membagi antar node dan OpenMP mengisi core di tiap node, yang relevan untuk Tucil 1 dan menjadi fondasi pola pikir untuk Tucil 4.

## 8. References

- OpenMP Architecture Review Board. OpenMP Application Programming Interface Version 5.2. 2021.
- Chandra, Menon, Dagum, Kohr, Maydan, McDonald. Parallel Programming in OpenMP. Morgan Kaufmann, 2001.
- Quinn. Parallel Programming in C with MPI and OpenMP. McGraw-Hill, 2004.
- Mattson, Sanders, Massingill. Patterns for Parallel Programming. Addison-Wesley, 2005.
- Amdahl. Validity of the single processor approach to achieving large scale computing capabilities. In Proceedings of AFIPS Spring Joint Computer Conference, 1967.
- Gustafson. Reevaluating Amdahl's law. Communications of the ACM, 1988.

## 9. How to Run

Prasyarat adalah compiler GCC, OpenCV 4, dan Docker jika memakai jalur container. Perintah kompilasi resmi pada spek memakai flag openmp tanpa huruf f, tetapi GCC yang dipakai di sini hanya menerima ejaan fopenmp sehingga perintah yang dipakai adalah varian kedua.

```sh
g++ mp.cpp -fopenmp -o mp $(pkg-config --cflags --libs opencv4)
./mp 1024 1024 1000 -0.75 0.1 0.1 out.jpg
```

Jumlah thread diatur lewat environment dan schedule lewat OMP_SCHEDULE yang bersifat opsional.

```sh
OMP_NUM_THREADS=4 ./mp 1024 1024 1000 -0.75 0.1 0.1 out.jpg
OMP_SCHEDULE="dynamic,1" OMP_NUM_THREADS=4 ./mp 2160 2160 50000 0.0 0.0 0.5 abyss.jpg
```

Jalur Docker yang reproducible memakai image tucil2-mp dengan 4 CPU yang di-pin.

```sh
bash open_mp/docker-omp.sh build
bash open_mp/docker-omp.sh shell
bash open_mp/docker-omp.sh benchmark output/benchmark-results.csv
```

Benchmark penuh mencakup 7 case pada thread 1, 2, 4, dan 8 dan menulis CSV beserta artefak JPG ke output.

```sh
bash open_mp/demo.sh
```
