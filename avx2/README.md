# Parallelization Report - Mandelbrot Set Plotting with AVX2

## Team Information

- **Team ID:** 3
- **Class:** IF3130 Sistem Paralel dan Terdistribusi

### Members

| Nama                        | NIM      |
| --------------------------- | -------- |
| Muhammad Aufar Rizqi Kusuma | 13524061 |
| Jason Edward Salim          | 13524034 |
| Bryan Pratama Putra Hendra  | 13524067 |
| Michael James Liman         | 13524106 |

## List of Contents

1. [Introduction](#1-introduction)
2. [Theory - Parallelizable Operations](#2-theory---parallelizable-operations)
3. [Code Changes and Implementation](#3-code-changes-and-implementation)
   - [3.1 Parallelization Strategy](#31-parallelization-strategy)
   - [3.2 Code Modifications](#32-code-modifications)
4. [Results and Evaluation](#4-results-and-evaluation)
   - [4.1 Correctness](#41-correctness)
   - [4.2 Performance Comparison](#42-performance-comparison)
   - [4.3 Speedup and Efficiency](#43-speedup-and-efficiency)
5. [Discussion](#5-discussion)
6. [Conclusion](#6-conclusion)
7. [Additional Notes](#7-additional-notes)
8. [References](#8-references)
9. [How to Run](#9-how-to-run)

## 1. Introduction

Tugas ini memparalelkan program Mandelbrot Set Plotting dengan set instruksi
AVX2 memakai compiler intrinsics dari `<immintrin.h>`, bukan assembly. Program
serial memetakan setiap piksel ke satu bilangan kompleks, mengiterasi
`z = z^2 + c` sampai orbit kabur (`|z|^2 > 4`) atau batas iterasi `k` tercapai,
lalu mewarnai piksel yang kabur dengan smoothing dan palet hijau lumut. Piksel
di dalam cardioid utama dan period-2 bulb langsung ditetapkan `n = k` (hitam).

Berbeda dari Tucil 1 (MPI) dan Tucil 2 (OpenMP) yang membagi baris ke proses
atau thread, Tucil 3 memakai paralelisme data di dalam satu thread: satu
register 256-bit menampung empat `double`, sehingga empat piksel diiterasi oleh
satu instruksi vektor. Tujuannya adalah menekan waktu Processing tanpa mengubah
satu byte pun citra keluaran.

## 2. Theory - Parallelizable Operations

Setiap piksel Mandelbrot independen: orbit piksel `(x, y)` hanya bergantung pada
koordinat kompleksnya sendiri. Karena itu empat piksel bertetangga pada baris
yang sama dapat diiterasi bersamaan sebagai empat lane SIMD. `ci` konstan
dalam satu baris, sedangkan `cr` berbeda per lane.

### Mengapa empat lane `double`, bukan delapan lane `float`

Register AVX2 selebar 256 bit memuat 4 `double` atau 8 `float`. Case `chaos` memiliki
`vW = 5e-10` pada lebar 2160 piksel, sehingga jarak antarpiksel sekitar
`2.3e-13`. Presisi `float` di sekitar `|c| ≈ 0.74` hanya sekitar `6e-8`, jauh
lebih besar dari jarak piksel, sehingga ribuan piksel akan runtuh ke koordinat
yang sama dan citra berubah. Program serial memakai `double`, maka versi AVX2
juga memakai `__m256d`.

### Divergensi lane

Keempat lane berhenti pada iterasi yang berbeda. Loop
vektor harus berjalan sampai lane paling lambat selesai, sementara lane yang
sudah kabur (atau interior) dibekukan dengan mask agar `zr`, `zi`, dan `n`
miliknya tidak terus berubah. Lane yang dibekukan tetap menempati slot register
tetapi tidak menghasilkan kerja berguna; rasio kerja berguna ini disebut
*okupansi lane* dan diukur pada Bab 5.

### Bagian yang tetap skalar

- Perhitungan `cr` per lane dan pemeriksaan cardioid/bulb (sekali per piksel).
- Smoothing (`sqrt`, `log`, `log2`, `pow`) dan palet. AVX2 tidak menyediakan
  intrinsic untuk fungsi transendental tersebut, dan aproksimasi vektor akan
  mengubah piksel. Bagian ini dikerjakan per lane setelah loop vektor selesai.
- Piksel sisa 1 sampai 3 di ujung baris ketika `w` tidak habis dibagi 4.
- `saveJPG` (encoder OpenCV), sama seperti versi serial.

Semua bagian skalar tersebut tetap dihitung ke dalam waktu Processing (kecuali
`saveJPG` yang masuk Output), sehingga speedup yang dilaporkan adalah speedup
program nyata, bukan speedup loop vektor saja.

## 3. Code Changes and Implementation

### 3.1 Parallelization Strategy

Program tetap satu thread dan satu proses. Untuk setiap baris `y`, loop `x`
melangkah 4 piksel sekaligus dan memanggil `computeFourPixels`; sisa `w % 4`
piksel dikerjakan `computePixelScalar`, yaitu salinan langsung badan loop
serial. Struktur folder:

```text
avx2/
  avx2.cpp            # main: parsing, cek CPU AVX2, loop baris, timing, stdout
  include/image.h     # Image, makeImage (indeks size_t), saveJPG
  include/palette.h   # palet identik dengan serial
  include/scalar.h    # computePixelScalar: satu piksel, identik serial (tail)
  include/simd.h      # computeFourPixels: empat orbit double dengan intrinsics
  benchmark-avx2.sh   # serial vs AVX2 untuk 7 case, SHA-256, CSV
  demo.sh             # kompilasi, uji tail/tepi, sprint dan abyss
  output/             # benchmark-results.csv, benchmark-runs.csv, sample/
```

Sebelum kernel dipanggil, `avx2.cpp` memeriksa dukungan CPU dengan
`__builtin_cpu_supports("avx2")`. Jika CPU tidak mendukung AVX2, program
berhenti dengan exit code 1, bukan diam-diam jatuh ke jalur skalar.

### 3.2 Code Modifications

**Before (serial version)**: satu piksel per iterasi loop.

```cpp
for (int x = 0; x < w; ++x) {
    double cr = cR - vW / 2.0 + ((x + 0.5) / w) * vW;
    // ... cardioid / bulb check ...
    while (zr*zr + zi*zi <= 4.0 && n < k) {
        double temp = zr*zr - zi*zi + cr;
        zi = 2.0 * zr * zi + ci;
        zr = temp;
        n++;
    }
    // ... smoothing, palette, write BGR ...
}
```

**After (AVX2 version)**: loop baris di `avx2.cpp`.

```cpp
const int groupedWidth = (w / 4) * 4;
for (int y = 0; y < h; ++y) {
    for (int x = 0; x < groupedWidth; x += 4)
        computeFourPixels(x, y, w, h, k, cR, cI, vW, buffer);
    for (int x = groupedWidth; x < w; ++x)          // tail 1..3 piksel
        computePixelScalar(x, y, w, h, k, cR, cI, vW, buffer);
}
```

Inti `computeFourPixels` di `include/simd.h`:

```cpp
const __m256d real = _mm256_loadu_pd(cr);          // cr empat lane
const __m256d imag = _mm256_set1_pd(ci);           // ci sama satu baris
__m256i counts = _mm256_loadu_si256(...iterations); // k untuk lane interior
__m256d zr = _mm256_setzero_pd(), zi = _mm256_setzero_pd();

for (;;) {
    const __m256d zrSquared = _mm256_mul_pd(zr, zr);
    const __m256d ziSquared = _mm256_mul_pd(zi, zi);
    const __m256d withinRadius =
        _mm256_cmp_pd(_mm256_add_pd(zrSquared, ziSquared), four, _CMP_LE_OQ);
    const __m256d active = _mm256_and_pd(
        withinRadius, _mm256_castsi256_pd(_mm256_cmpgt_epi64(limit, counts)));
    if (_mm256_movemask_pd(active) == 0) break;     // semua lane selesai

    const __m256d newZr = _mm256_add_pd(_mm256_sub_pd(zrSquared, ziSquared), real);
    const __m256d newZi = _mm256_add_pd(_mm256_mul_pd(_mm256_mul_pd(two, zr), zi), imag);
    zr = _mm256_blendv_pd(zr, newZr, active);      // update hanya lane aktif
    zi = _mm256_blendv_pd(zi, newZi, active);
    counts = _mm256_add_epi64(counts,
                              _mm256_and_si256(_mm256_castpd_si256(active), one));
}
// simpan zr, zi, counts ke array lalu smoothing + palet per lane (skalar)
```

**Explanation of changes**

- Mask aktif adalah `|z|^2 <= 4` dan `n < k`, persis kondisi `while` serial.
  `_CMP_LE_OQ` mengembalikan false untuk NaN, sama seperti operator `<=`.
- `_mm256_blendv_pd` hanya memperbarui `zr`/`zi` pada lane aktif, sehingga
  nilai yang dipakai smoothing adalah nilai saat lane tersebut kabur.
  Counter dinaikkan dengan `active AND 1` (integer 64-bit, `_mm256_add_epi64`).
- `_mm256_movemask_pd` mengakhiri loop ketika tidak ada lane aktif lagi.
  Lane interior diinisialisasi `n = k`, sehingga tidak pernah aktif dan grup
  yang keempat lanenya interior langsung selesai.
- Urutan floating point mengikuti serial: `newZr = (zr*zr - zi*zi) + cr` dan
  `newZi = (2*zr)*zi + ci`. Tidak ada FMA karena `-mavx2` tidak mengaktifkan
  `-mfma`, dan `objdump` biner final tidak memuat instruksi `vfmadd*`. `cr`
  dihitung dengan rumus serial untuk tiap lane, bukan dengan menambah `vW / w`
  berulang yang mengakumulasi error.
- Indeks citra memakai `size_t`, dan grup hanya dipanggil untuk `x + 3 < w`,
  sehingga tidak ada akses di luar buffer.

## 4. Results and Evaluation

Pengukuran dilakukan pada AMD Ryzen 9 8945HS (Zen 4, AVX2 + FMA tersedia di
CPU), WSL2 Ubuntu 24.04.2 LTS (kernel 5.15.167.4, 6 vCPU dan 11 GiB untuk VM, hanya
1 thread yang dipakai program), GCC 13.3.0, OpenCV 4.6.0. Kedua biner dibangun
oleh benchmark terdahulu sebelum revisi spek 06 Oktober 2026, tanpa flag
optimasi. Baseline yang digunakan pada pengukuran itu adalah serial dengan
rumus viewport yang telah diperbaiki:

```sh
g++ serial/serial_corrected.cpp -o serial `pkg-config --cflags --libs opencv4`
g++ -mavx2 avx2.cpp -o avx2 `pkg-config --cflags --libs opencv4`
```

Revisi spek kini memperbolehkan `-O2` khusus untuk AVX2. Skrip benchmark dan
Makefile sekarang menggunakan `-O2` untuk serial dan AVX2 agar perbandingan
memakai tingkat optimisasi yang sama. Hasil tabel tanpa optimisasi di bawah
adalah pengukuran terdahulu, sedangkan tabel `-O2` mencatat pengukuran dengan
flag yang kini diperbolehkan.

Serial dan AVX2 dijalankan bergantian per case pada mesin yang sama, 3 kali
untuk ketujuh case (3 Oktober 2026, commit `2cdaecb` untuk sumber kode). Nilai
yang dilaporkan adalah median Processing dari 3 run, dipilih terpisah untuk
serial dan untuk AVX2; nilai Output diambil dari run yang sama dengan median
Processing tersebut. Data mentah seluruh run ada di
`avx2/output/benchmark-runs.csv`, data median di
`avx2/output/benchmark-results.csv`.

Dua record diukur ulang. Pada run 2, `resolution` AVX2 mencatat Output
-2295 ms. `std::chrono::high_resolution_clock` di libstdc++ adalah
`system_clock` yang tidak monotonik, sehingga sinkronisasi jam WSL di tengah
pengukuran menghasilkan durasi negatif. Record tersebut dibuang dan case
`resolution` run 2 dijalankan ulang. Run 3 `universal` terhenti karena memori
host hampir habis dan juga dijalankan ulang. Keduanya memakai biner dan mesin
yang sama.

### 4.1 Correctness

Kebenaran diperiksa dengan SHA-256 JPG serial dan JPG AVX2 untuk parameter
yang identik. Seluruh 21 pasangan (7 case x 3 run) cocok, dan hash tiap case
sama di ketiga run.

| Case       | Ukuran x k           | SHA-256 (16 digit awal) | Sama dengan serial |
| ---------- | -------------------- | ----------------------- | ------------------ |
| sprint     | 1024 x 1024, 1000    | `66e4cdb507c14921`      | yes (3/3)          |
| resolution | 8192 x 8192, 500     | `9ac598bb178bb3ec`      | yes (3/3)          |
| abyss      | 2160 x 2160, 50000   | `14c21939fd7fa9ea`      | yes (3/3)          |
| chaos      | 2160 x 2160, 15000   | `a4f6fa060ba70c81`      | yes (3/3)          |
| needle     | 4096 x 4096, 20000   | `d34dc5ebf4cb140f`      | yes (3/3)          |
| denormal   | 2160 x 2160, 30000   | `f48768d98d59381a`      | yes (3/3)          |
| universal  | 8192 x 8192, 20000   | `1b369da9d1e5a374`      | yes (3/3)          |

Ketujuh case resmi memiliki lebar kelipatan 4, sehingga jalur tail tidak
teruji olehnya. Karena itu diuji juga lebar 1, 2, 3, 4, 5, 7, 8, 9, ukuran
persegi panjang 3 x 2 dan 7 x 5, `k = 1`, viewport interior penuh
(`cR = 0, cI = 0, vW = 0.01`), viewport eksterior penuh (`cR = cI = 3`), dan
641 x 479 yang mencampur interior, batas, dan eksterior. Semua JPG identik
dengan serial. Sebagai pemeriksaan yang lebih ketat daripada hash JPG (JPEG
bersifat lossy), buffer BGR mentah jalur AVX2 dibandingkan byte per byte dengan
jalur skalar pada 319 konfigurasi, termasuk 300 parameter acak dan koordinat
`chaos`/`denormal` pada lebar yang tidak habis dibagi 4. Semuanya identik.

| Serial Output                                   | AVX2 Output                                 |
| ----------------------------------------------- | ------------------------------------------- |
| ![serial sprint](output/sample/sprint-serial.jpg) | ![avx2 sprint](output/sample/sprint-avx2.jpg) |

### 4.2 Performance Comparison

#### Serial Version

| Case       | Parameters (w x h, k) | Processing Time (ms) | Output Time (ms) | Total Time (ms) |
| ---------- | --------------------- | -------------------- | ---------------- | --------------- |
| sprint     | 1024 x 1024, 1000     | 636                  | 4                | 640             |
| resolution | 8192 x 8192, 500      | 8320                 | 197              | 8517            |
| abyss      | 2160 x 2160, 50000    | 103068               | 18               | 103086          |
| chaos      | 2160 x 2160, 15000    | 31438                | 17               | 31455           |
| needle     | 4096 x 4096, 20000    | 55148                | 53               | 55201           |
| denormal   | 2160 x 2160, 30000    | 28626                | 15               | 28641           |
| universal  | 8192 x 8192, 20000    | 75862                | 249              | 76111           |

#### Parallel Version (AVX2, 4 lane double, 1 thread)

| Case       | Parameters (w x h, k) | Processing Time (ms) | Output Time (ms) | Total Time (ms) |
| ---------- | --------------------- | -------------------- | ---------------- | --------------- |
| sprint     | 1024 x 1024, 1000     | 683                  | 7                | 690             |
| resolution | 8192 x 8192, 500      | 6741                 | 190              | 6931            |
| abyss      | 2160 x 2160, 50000    | 97685                | 18               | 97703           |
| chaos      | 2160 x 2160, 15000    | 29144                | 16               | 29160           |
| needle     | 4096 x 4096, 20000    | 52476                | 50               | 52526           |
| denormal   | 2160 x 2160, 30000    | 26214                | 17               | 26231           |
| universal  | 8192 x 8192, 20000    | 78444                | 250              | 78694           |

Rentang Processing antar run (min sampai max) untuk serial / AVX2: sprint
590-689 / 632-712, resolution 8284-9143 / 6403-7082, abyss 100548-110930 /
97668-100555, chaos 31354-32595 / 28576-29488, needle 54552-55685 /
52101-52791, denormal 28419-28937 / 26200-26529, universal 74691-76516 /
77640-79039. Output setara di kedua versi karena `saveJPG` identik.

### 4.3 Speedup and Efficiency

- **Speedup** = Processing serial / Processing AVX2.
- **Efisiensi per lane** = Speedup / 4. Ini metrik teoretis okupansi register,
  bukan utilisasi core; program hanya memakai satu core.
- **Speedup total** = (Processing + Output) serial / (Processing + Output) AVX2.

| Case       | Speedup | Efisiensi per lane | Speedup total |
| ---------- | ------- | ------------------ | ------------- |
| sprint     | 0.93    | 0.23               | 0.93          |
| resolution | 1.23    | 0.31               | 1.23          |
| abyss      | 1.06    | 0.26               | 1.06          |
| chaos      | 1.08    | 0.27               | 1.08          |
| needle     | 1.05    | 0.26               | 1.05          |
| denormal   | 1.09    | 0.27               | 1.09          |
| universal  | 0.97    | 0.24               | 0.97          |

Dengan perintah kompilasi resmi, AVX2 hanya sedikit lebih cepat (1.05x sampai
1.23x) pada lima case dan sedikit lebih lambat pada `sprint` dan `universal`.
Bab 5 menjelaskan penyebabnya berdasarkan pengukuran tambahan.

## 5. Discussion

Speedup jauh di bawah 4x. Untuk mencari penyebabnya, dilakukan dua pengukuran
diagnostik tambahan. Keduanya bukan hasil resmi dan hanya dijalankan
sekali (`n = 1`) per case.

### (a) Okupansi lane

Sebuah profiler menjalankan orbit referensi untuk setiap
grup 4 piksel dan menghitung jumlah iterasi berguna (`L`, jumlah `n` seluruh
lane) serta jumlah iterasi vektor yang benar-benar dijalankan loop bermask
(`V`, maksimum `n` di tiap grup). Okupansi = `L / (4V)`.

| Case       | Rata-rata iterasi/piksel | Piksel interior via precheck | Piksel mencapai k | Okupansi lane |
| ---------- | ------------------------ | ---------------------------- | ----------------- | ------------- |
| sprint     | 77.0                     | 18.54%                       | 4.20%             | 0.79          |
| resolution | 2.3                      | 0.00%                        | 0.00%             | 1.00          |
| abyss      | 3658.0                   | 72.81%                       | 7.29%             | 0.97          |
| chaos      | 1091.3                   | 0.00%                        | 0.00%             | 0.98          |
| needle     | 527.8                    | 0.43%                        | 2.37%             | 0.95          |
| denormal   | 1010.9                   | 0.00%                        | 0.00%             | 0.97          |
| universal  | 165.2                    | 0.00%                        | 0.02%             | 0.83          |

Divergensi lane bukan penyebab utama: okupansi 0.95 sampai 0.98
pada case berat. Batas atas speedup dari divergensi saja adalah `4 x okupansi`,
yaitu sekitar 3.8x sampai 3.9x untuk `abyss`, `chaos`, `needle`, dan
`denormal`. Okupansi terendah ada di `sprint` (0.79) dan `universal` (0.83),
yaitu dua case dengan banyak batas tajam antara piksel cepat kabur dan piksel
lambat dalam satu grup.

### (b) Biaya satu iterasi vektor tanpa optimasi

Speedup dapat diuraikan persis sebagai `4 x okupansi / r`, dengan `r` = (waktu per iterasi vektor) /
(waktu per iterasi skalar). Dari data median:

| Case      | ns / iterasi skalar | ns / iterasi vektor | r    |
| --------- | ------------------- | ------------------- | ---- |
| abyss     | 6.04                | 22.23               | 3.68 |
| chaos     | 6.17                | 22.40               | 3.63 |
| needle    | 6.23                | 22.45               | 3.61 |
| denormal  | 6.07                | 21.64               | 3.57 |
| universal | 6.84                | 23.50               | 3.43 |

Satu iterasi vektor empat lane memakan waktu sekitar 3.6 kali satu iterasi
skalar, sehingga hampir seluruh keuntungan 4 lane habis. Contoh: `universal`
memberi `4 x 0.83 / 3.43 = 0.97`, sesuai speedup terukur. Kode mesin
menunjukkan penyebabnya: tanpa `-O`, GCC memperlakukan tiap intrinsic sebagai
fungsi inline yang argumen dan hasilnya tetap disimpan ke stack. Fungsi
`computeFourPixels` hasil kompilasi resmi memuat 108 instruksi `vmov*`
256-bit (register `ymm`) ke dan dari stack, dan setiap `vmulpd` diapit
beberapa store dan load. Versi `-O2` dari sumber yang sama hanya memuat 6.
Versi serial tanpa `-O` juga menyimpan variabel ke stack, tetapi hanya 8 byte
per operasi skalar.

Pengukuran `-O2` berikut menggunakan flag yang kini diperbolehkan (tanpa `-mfma`,
tanpa `-ffast-math`; tetap tidak ada instruksi FMA dan ketujuh citra tetap
identik dengan serial `-O2`):

| Case       | Serial -O2 (ms) | AVX2 -O2 (ms) | Speedup -O2 | r -O2 |
| ---------- | --------------- | ------------- | ----------- | ----- |
| sprint     | 219             | 126           | 1.74        | 1.82  |
| resolution | 4178            | 3961          | 1.05        | 3.79  |
| abyss      | 35401           | 13376         | 2.65        | 1.47  |
| chaos      | 11028           | 4290          | 2.57        | 1.52  |
| needle     | 19454           | 7996          | 2.43        | 1.56  |
| denormal   | 10262           | 3964          | 2.59        | 1.50  |
| universal  | 28223           | 14568         | 1.94        | 1.71  |

Dengan `-O2`, `r` turun ke sekitar 1.5 dan speedup naik menjadi 2.4x sampai
2.65x pada case berat. Kernel SIMD-nya sendiri efektif; build tanpa optimisasi
menunjukkan dampak kode mesin yang kurang efisien. Sisa jarak ke 4x pada `-O2`
tidak diukur terpisah. Kandidat penyebabnya adalah rantai dependensi
`zr -> zr*zr -> newZr` yang latensinya tidak tersembunyi pada satu grup,
`blendv` dan perbandingan mask tambahan, serta bagian skalar (`cr`, precheck,
smoothing, palet).

### Analisis per case

- `resolution` memiliki rata-rata hanya 2.3 iterasi per piksel. Orbit hampir
  tidak berperan, jadi speedup 1.23x pada build resmi hampir pasti berasal
  dari biaya per piksel, bukan dari loop vektor. Dugaan kami (tidak
  diprofil terpisah): versi AVX2 menghitung `ci` sekali per grup dan menulis
  BGR langsung ke buffer, sedangkan serial menghitung `ci` per piksel dan
  menulis lewat tiga pemanggilan `out.at(x, y, ch)` yang masing-masing
  memanggil `at(x, y)` dan tidak di-inline tanpa `-O`. Pada `-O2` perbedaan
  itu hampir hilang (1.05x). Case ini dibatasi biaya per piksel dan smoothing
  skalar, bukan iterasi.
- `sprint` dan `universal` lebih lambat pada build resmi karena okupansinya
  terendah (0.79 dan 0.83) dan `r` tanpa optimasi sudah sekitar 3.4.
- Pada `abyss`, 72.81% piksel langsung ditetapkan interior oleh precheck tanpa
  iterasi, dan 7.29% piksel iterasi sampai `k = 50000`. Piksel interior yang
  tidak tertangkap precheck tersebut berkelompok rapat, sehingga okupansinya
  tetap tinggi (0.97).
- `chaos` dan `denormal` tetap identik byte per byte dengan jarak piksel
  `2.3e-13` dan `4.6e-12`, jauh di bawah presisi `float` sekitar `6e-8`
  yang dibahas di Bab 2.

### Keterbatasan eksperimen

Laptop dan WSL2 tidak sepenuhnya terisolasi (frekuensi boost dan beban latar
Windows tidak dikunci), sehingga variasi antar run mencapai sekitar 17% pada
`sprint` (serial 590-689 ms) dan 10% pada `abyss` serial. Median dari 3 run
meredam sebagian variasi ini. Pengukuran diagnostik `-O2` dan profil okupansi
hanya `n = 1`.

## 6. Conclusion

Paralelisasi AVX2 benar: 21 citra benchmark dan seluruh uji tail dan tepi
identik byte per byte dengan versi serial. Dengan perintah kompilasi resmi
tanpa optimasi, paralelisasi ini hanya sedikit efektif: speedup 0.93x
sampai 1.23x, dengan efisiensi per lane 0.23 sampai 0.31. Pengukuran
menunjukkan penyebabnya bukan divergensi lane (okupansi 0.79 sampai 0.98),
melainkan biaya satu iterasi vektor yang sekitar 3.6 kali iterasi skalar karena
setiap hasil intrinsic disimpan ke stack ketika kompilasi tanpa `-O`. Kernel
yang sama mencapai 2.4x sampai 2.65x pada case berat ketika dikompilasi dengan
`-O2`. Trade-off utama AVX2 dibanding OpenMP adalah bahwa kecepatannya
bergantung pada kualitas kode mesin dalam satu core, bukan pada jumlah core.

## 7. Additional Notes

- Optimasi compiler: hambatan terbesar pada build resmi adalah kode `-O0`,
  bukan algoritma SIMD. Jika aturan pengumpulan mengizinkan `-O2`, angka
  diagnostik Bab 5 menunjukkan potensi 2.4x sampai 2.65x.
- Beberapa grup per iterasi: memproses dua grup `__m256d` (8 piksel) dalam
  satu loop dapat menyembunyikan latensi rantai `zr*zr` karena kedua grup
  independen. Ini relevan setelah optimasi compiler diaktifkan.
- Mengisi ulang lane: lane yang sudah kabur dapat langsung diisi piksel
  berikutnya alih-alih menunggu lane terlambat. Dengan okupansi 0.95 sampai
  0.98 pada case berat, keuntungannya kecil kecuali pada `sprint` dan
  `universal`.
- FMA: CPU uji mendukung FMA, tetapi `vfmadd` membulatkan sekali untuk
  `a*b+c` sehingga beberapa piksel di batas escape dapat berubah. Opsi ini
  sengaja tidak dipakai agar keluaran identik dengan serial.
- Timer: `high_resolution_clock` pada libstdc++ tidak monotonik. Mengganti
  timer di serial dan AVX2 ke `std::chrono::steady_clock` akan mencegah durasi
  negatif seperti pada run 2 `resolution`.
- Hibrida: OpenMP membagi baris ke core, dan AVX2 memproses empat piksel per
  instruksi di dalam setiap core, sehingga keduanya dapat digabung.

## 8. References

- Intel Corporation. *Intel Intrinsics Guide*.
  https://www.intel.com/content/www/us/en/docs/intrinsics-guide/
- Intel Corporation. *Intel 64 and IA-32 Architectures Software Developer's
  Manual*, Volume 2 (Instruction Set Reference).
- Free Software Foundation. *Using the GNU Compiler Collection*: x86 Options
  (`-mavx2`, `-mfma`) dan x86 Built-in Functions (`__builtin_cpu_supports`).
- Hennessy, Patterson. *Computer Architecture: A Quantitative Approach*,
  6th ed., Chapter 4 (Data-Level Parallelism in Vector, SIMD, and GPU
  Architectures). Morgan Kaufmann, 2017.
- Fog. *Optimizing software in C++* dan *Instruction tables*. Technical
  University of Denmark, https://www.agner.org/optimize/
- OpenCV. *Image file reading and writing* (`cv::imwrite`), OpenCV 4.6.0
  documentation.
- Amdahl. Validity of the single processor approach to achieving large scale
  computing capabilities. AFIPS Spring Joint Computer Conference, 1967.

## 9. How to Run

### 9.1 Prasyarat

Linux atau WSL2 dengan GCC, OpenCV 4 development files,
`pkg-config`, dan CPU yang mendukung AVX2 (cek dengan
`grep -o -m1 -w avx2 /proc/cpuinfo`). Pada Ubuntu:

```sh
sudo apt-get install build-essential pkg-config libopencv-dev
```

### 9.2 Kompilasi

Perintah resmi, dijalankan dari folder `avx2/`:

```sh
cd avx2
g++ -O2 -mavx2 avx2.cpp -o avx2 `pkg-config --cflags --libs opencv4`
```

### 9.3 Eksekusi

```sh
./avx2 <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>
./avx2 1024 1024 1000 -0.75 0.1 0.1 sprint.jpg > sprint.txt
```

Stdout berisi parameter, `Program Type : Parallel (AVX2)`, serta waktu
Processing dan Output dalam milidetik. Pada CPU tanpa AVX2 program mencetak
`Error: this CPU does not support AVX2` dan keluar dengan exit code 1.

### 9.4 Makefile

```sh
make          # kompilasi dengan -O2 dan -mavx2
make run      # render kecil 5 x 3 ke output/out.jpg dan output/out.txt
make bench    # menjalankan benchmark-avx2.sh
make clean    # menghapus biner dan output/out.*
```

### 9.5 Benchmark dan demo

```sh
./benchmark-avx2.sh                    # 7 case, menimpa output/benchmark-results.csv
CASES="sprint chaos" ./benchmark-avx2.sh "$PWD/output/smoke.csv"   # subset case
./demo.sh                              # git status/log, kompilasi, uji tail/tepi, sprint, abyss
```

Argumen path CSV yang relatif diartikan relatif terhadap root repositori, jadi
gunakan path absolut seperti contoh di atas agar CSV final tidak tertimpa.

`benchmark-avx2.sh` mengompilasi serial dan AVX2, menjalankan keduanya
berurutan, membandingkan SHA-256 JPG, dan keluar dengan kode nonzero bila ada
citra yang berbeda. Citra dan stdout per case disimpan di
`output/benchmark/<case>/` (tidak di-commit).
