# Laporan Paralelisasi Mandelbrot dengan Open MPI

## Informasi Kelompok

- **ID kelompok:** 3
- **Kelas:** IF3130 Sistem Paralel dan Terdistribusi

| Nama | NIM |
| --- | --- |
| Muhammad Aufar Rizqi Kusuma | 13524061 |
| Jason Edward Salim | 13524034 |
| Bryan Pratama Putra Hendra | 13524067 |
| Michael James Liman | 13524106 |

## Daftar Isi

1. [Pendahuluan](#1-pendahuluan)
2. [Teori Operasi yang Dapat Diparalelkan](#2-teori-operasi-yang-dapat-diparalelkan)
3. [Perubahan dan Implementasi](#3-perubahan-dan-implementasi)
4. [Hasil dan Evaluasi](#4-hasil-dan-evaluasi)
5. [Diskusi](#5-diskusi)
6. [Kesimpulan](#6-kesimpulan)
7. [Catatan Tambahan](#7-catatan-tambahan)
8. [Referensi](#8-referensi)
9. [Cara Menjalankan](#9-cara-menjalankan)

## 1. Pendahuluan

Program menghasilkan citra himpunan Mandelbrot dari parameter ukuran citra,
batas iterasi, pusat viewport, dan lebar viewport. Tidak ada citra masukan;
warna setiap piksel ditentukan dari hasil *escape-time algorithm* pada sebuah
titik di bidang kompleks.

Tujuan tugas ini adalah memindahkan komputasi piksel ke beberapa proses dengan
Open MPI. Implementasi harus memakai *distributed memory* dan *message
passing*, tidak memakai multithreading, serta tetap menghasilkan citra yang
konsisten untuk jumlah proses yang berbeda.

## 2. Teori Operasi yang Dapat Diparalelkan

Nilai sebuah piksel hanya bergantung pada koordinat piksel dan parameter
Mandelbrot. Piksel tersebut tidak bergantung pada hasil piksel lain. Karena
itu, baris citra dapat dibagi menjadi blok-blok kontigu dan dihitung secara
independen oleh proses MPI yang berbeda.

Bagian yang diparalelkan adalah:

- pemetaan koordinat piksel ke bilangan kompleks;
- pemeriksaan main cardioid dan period-2 bulb;
- iterasi escape-time dan smoothing;
- pemetaan hasil iterasi ke warna.

Penyimpanan JPG tidak diparalelkan. Seluruh potongan citra dikumpulkan ke rank
0 dan hanya rank 0 yang memanggil `saveJPG`. Cara ini mencegah beberapa proses
menulis berkas keluaran yang sama.

## 3. Perubahan dan Implementasi

### 3.1 Strategi Paralelisasi

Tinggi citra dibagi secara *balanced contiguous block*. Untuk tinggi `h`, rank
`rank`, dan jumlah proses `size`, rentang baris dihitung dengan:

```text
base  = h / size
rem   = h % size
start = rank * base + min(rank, rem)
count = base + (rank < rem ? 1 : 0)
end   = start + count
```

Sisa baris diberikan satu per satu kepada rank dengan nomor terkecil. Sebagai
contoh, `h=7` dan `size=4` menghasilkan jumlah baris `2, 2, 2, 1`. Pengujian
unit terhadap kasus ini dan jumlah total tujuh baris berhasil.

Setiap rank menyimpan hasilnya dalam `localBuf`. Rank 0 membangun
`recvcounts` dan `displs` berdasarkan rentang yang sama, lalu
`MPI_Gatherv` menyusun kembali seluruh baris dalam urutan semula.

Alur implementasi:

```text
MPI_Barrier
  -> setiap rank computeRows(start, end)
  -> MPI_Gatherv ke rank 0
  -> MPI_Reduce(MAX waktu processing)
  -> rank 0 saveJPG dan mencetak laporan
  -> MPI_Finalize
```

Waktu `Processing` mencakup komputasi lokal dan `MPI_Gatherv`. Nilai yang
dilaporkan adalah waktu maksimum seluruh rank, sebab program baru benar-benar
selesai menghitung ketika rank paling lambat selesai.

### 3.2 Modifikasi Kode

Pada program serial, semua baris dihitung oleh satu proses:

```cpp
for (int y = 0; y < h; ++y) {
    for (int x = 0; x < w; ++x) {
        // hitung dan simpan piksel (x, y)
    }
}
```

Pada implementasi MPI, setiap proses hanya menghitung rentangnya sendiri:

```cpp
RowRange range = getRowRange(h, rank, size);
int count = range.end - range.start;
std::vector<unsigned char> localBuf(
    static_cast<size_t>(count) * w * 3);

computeRows(range.start, range.end, w, h, k,
            cR, cI, vW, localBuf.data());
```

Potongan dengan ukuran yang mungkin berbeda dikumpulkan menggunakan
`MPI_Gatherv`:

```cpp
MPI_Gatherv(localBuf.data(), localCount, MPI_UNSIGNED_CHAR,
            rank == 0 ? fullBuf.data() : nullptr,
            recvcounts.data(), displs.data(),
            MPI_UNSIGNED_CHAR, 0, MPI_COMM_WORLD);
```

Implementasi dipisah menjadi:

- `mpi.cpp`: parsing parameter, siklus hidup MPI, timing, dan output;
- `include/mandelbrot.h`: kernel perhitungan baris;
- `include/distribute.h`: pembagian rentang baris;
- `include/gather.h`: rencana dan operasi gather;
- `include/image.h`: representasi citra dan penyimpanan JPG;
- `include/palette.h`: palet custom hijau lumut/zaitun yang dipakai serial dan MPI.

## 4. Hasil dan Evaluasi

### Lingkungan dan Metodologi

Pengukuran dilakukan pada 21 September 2026 dengan lingkungan berikut:

- host WSL2 pada AMD Ryzen 5 5600H (6 core/12 logical CPU) dan RAM 7,5 GiB;
- Docker Engine 29.1.3 dan image Ubuntu 24.04;
- empat container `mpi-node1` sampai `mpi-node4` pada private bridge
  `172.28.0.0/24`;
- setiap container dibatasi 1 logical CPU yang berbeda dan RAM 1 GiB;
- GCC 13.3.0, Open MPI 4.1.6, dan OpenCV 4.6.0 di dalam image;
- tanpa flag optimisasi `-O1`, `-O2`, atau sejenisnya;
- satu eksekusi serial, MPI-2, dan MPI-4 untuk setiap test case.

Eksekusi serial berjalan pada `mpi-node1`. MPI-2 memakai `mpi-node1` dan
`mpi-node2`, sedangkan MPI-4 memakai keempat node, tepat satu rank per node.
Sebelum benchmark, `mpirun hostname` memverifikasi empat hostname unik. Source
dan executable tersedia melalui bind mount yang sama, sedangkan Open MPI
meluncurkan proses antarnode melalui SSH pada jaringan bridge Docker.

Empat node ini adalah container terpisah dengan batas CPU/RAM dan namespace
masing-masing, tetapi tetap berbagi kernel dan mesin fisik host. Dengan
demikian, hasil mengukur konfigurasi multinode Docker yang diminta, bukan
empat VM fisik/virtual dengan kernel dan jaringan host yang terpisah.

### 4.1 Correctness

Correctness diverifikasi dengan membandingkan SHA-256 berkas JPG dari
eksekusi serial, dua proses, dan empat proses. Semua gambar identik secara
byte untuk setiap test case.

| Test case | Serial = MPI-2 = MPI-4 | Awalan SHA-256 |
| --- | :---: | --- |
| sprint | Ya | `66e4cdb507c1` |
| resolution | Ya | `9ac598bb178b` |
| abyss | Ya | `14c21939fd7f` |
| chaos | Ya | `a4f6fa060ba7` |
| needle | Ya | `d34dc5ebf4cb` |
| denormal | Ya | `f48768d98d59` |
| universal | Ya | `1b369da9d1e5` |

Kernel MPI mempertahankan pemetaan koordinat, cardioid/bulb check, escape loop,
smoothing, dan palet custom hijau lumut/zaitun dari kode serial. Kesamaan byte serial, MPI-2, dan MPI-4
membuktikan bahwa pembagian serta penggabungan baris tidak mengubah hasil.
Kolom `serial_equals_mpi2`, `serial_equals_mpi4`, dan `mpi2_equals_mpi4` pada
CSV mencatat pemeriksaan ini secara eksplisit.

### 4.2 Perbandingan Performa

#### Serial

| Test case | Parameter utama (`w×h`, `k`) | Processing (ms) | Output (ms) | Total (ms) |
| --- | --- | ---: | ---: | ---: |
| sprint | 1024×1024, 1.000 | 666 | 33 | 699 |
| resolution | 8192×8192, 500 | 9.121 | 155 | 9.276 |
| abyss | 2160×2160, 50.000 | 119.357 | 19 | 119.376 |
| chaos | 2160×2160, 15.000 | 36.107 | 14 | 36.121 |
| needle | 4096×4096, 20.000 | 63.819 | 53 | 63.872 |
| denormal | 2160×2160, 30.000 | 33.473 | 15 | 33.488 |
| universal | 8192×8192, 20.000 | 86.879 | 294 | 87.173 |

#### MPI

| Test case | Proses | Processing (ms) | Output (ms) | Total (ms) |
| --- | ---: | ---: | ---: | ---: |
| sprint | 2 | 388 | 6 | 394 |
| sprint | 4 | 215 | 6 | 221 |
| resolution | 2 | 3.932 | 154 | 4.086 |
| resolution | 4 | 2.119 | 156 | 2.275 |
| abyss | 2 | 120.085 | 14 | 120.099 |
| abyss | 4 | 108.578 | 15 | 108.593 |
| chaos | 2 | 18.298 | 14 | 18.312 |
| chaos | 4 | 9.680 | 17 | 9.697 |
| needle | 2 | 61.635 | 50 | 61.685 |
| needle | 4 | 60.425 | 71 | 60.496 |
| denormal | 2 | 17.309 | 17 | 17.326 |
| denormal | 4 | 8.836 | 15 | 8.851 |
| universal | 2 | 58.935 | 212 | 59.147 |
| universal | 4 | 41.518 | 234 | 41.752 |

### 4.3 Speedup dan Efficiency

Perhitungan menggunakan waktu `Processing`:

```text
speedup(p)   = processing serial / processing MPI-p
efficiency(p) = speedup(p) / p
```

| Test case | Speedup 2 | Efficiency 2 | Speedup 4 | Efficiency 4 |
| --- | ---: | ---: | ---: | ---: |
| sprint | 1,716× | 85,8% | 3,098× | 77,4% |
| resolution | 2,320× | 116,0% | 4,304× | 107,6% |
| abyss | 0,994× | 49,7% | 1,099× | 27,5% |
| chaos | 1,973× | 98,7% | 3,730× | 93,3% |
| needle | 1,035× | 51,8% | 1,056× | 26,4% |
| denormal | 1,934× | 96,7% | 3,788× | 94,7% |
| universal | 1,474× | 73,7% | 2,093× | 52,3% |
| **Rata-rata aritmetika** | **1,635×** | **81,8%** | **2,738×** | **68,5%** |

Nilai lebih dari 100% pada `resolution` adalah *superlinear speedup* dalam satu
pengukuran. Penyebab yang mungkin adalah efek cache, kondisi sistem, dan
perbedaan locality ketika working set dibagi. Karena setiap konfigurasi hanya
diukur sekali, angka ini tidak boleh digeneralisasi tanpa beberapa pengulangan
dan penggunaan median.

## 5. Diskusi

Pendekatan blok baris kontigu sederhana dan memiliki biaya metadata kecil.
`MPI_Gatherv` juga menangani tinggi yang tidak habis dibagi jumlah proses.
Correctness tidak berubah saat jumlah proses dinaikkan dari dua menjadi empat.

Jumlah baris yang seimbang tidak selalu berarti jumlah pekerjaan yang
seimbang. Piksel yang segera keluar hanya membutuhkan sedikit iterasi,
sedangkan piksel dekat batas Mandelbrot dapat membutuhkan ribuan iterasi.
Karena waktu akhir memakai maksimum semua rank, satu blok baris yang lebih
berat menahan rank lainnya. Hal ini tampak pada:

- `abyss`, yang hanya meningkat dari 0,994× menjadi 1,099×;
- `universal`, dengan efficiency MPI-4 sebesar 52,3%;
- `needle`, yang hanya mencapai 1,056× pada empat proses.

Komunikasi `MPI_Gatherv`, sinkronisasi, dan alokasi buffer menambah overhead,
terutama ketika komputasi per piksel ringan. Waktu output tidak memperoleh
speedup karena hanya rank 0 yang menyimpan JPG. Ini disengaja agar keluaran
aman dan deterministik.

## 6. Kesimpulan

Paralelisasi berhasil menghasilkan JPG yang identik untuk dua dan empat proses
pada seluruh tujuh test case. Pada empat node Docker, rata-rata speedup adalah
1,635× pada dua proses dan 2,738× pada empat proses. Hasil terbaik muncul ketika
beban iterasi tersebar cukup merata, sedangkan distribusi statis per baris
kurang efektif pada viewport dengan konsentrasi piksel berat di sebagian baris.

Strategi ini memenuhi model distributed-memory Open MPI dan menjaga proses
output tetap terpusat. Trade-off utamanya adalah kesederhanaan implementasi
dibanding potensi load imbalance dan overhead gather.

## 7. Catatan Tambahan

Pengembangan berikutnya dapat mencoba blok 2D, distribusi siklik, atau
penjadwalan dinamis master-worker untuk meratakan jumlah iterasi antar-rank.
Pendekatan tersebut perlu dibandingkan dengan tambahan biaya pesan. Hybrid
MPI dan OpenMP juga dapat dievaluasi pada pekerjaan terpisah, tetapi sengaja
tidak digunakan pada tugas Open MPI ini karena multithreading dilarang.

Skrip `benchmark.sh` menjalankan seluruh tujuh test case, mencatat timing dan
checksum serial/MPI ke CSV, serta menyimpan JPG dan stdout setiap konfigurasi.

## 8. Referensi

1. Spesifikasi resmi Tugas Kecil 1 Open MPI
2. Dokumentasi fungsi kolektif dan runtime Open MPI yang terpasang.
3. Dokumentasi `cv::imwrite` OpenCV yang terpasang.

## 9. Cara Menjalankan

### 9.1 Dependensi

Pada Ubuntu/Debian, pasang compiler, Open MPI, dan OpenCV development package:

```bash
sudo apt-get update
sudo apt-get install build-essential openmpi-bin libopenmpi-dev libopencv-dev
```

### 9.2 Kompilasi

```bash
cd open_mpi
make
```

Perintah ekuivalennya:

```bash
mpic++ mpi.cpp -o mpi -Iinclude $(pkg-config --cflags --libs opencv4)
```

Tidak ada flag optimisasi compiler yang digunakan.

### 9.3 Eksekusi Lokal

Format umum:

```bash
mpirun -n <jumlah-proses> ./mpi \
  <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>
```

Contoh:

```bash
mpirun -n 2 ./mpi 1024 1024 1000 -0.75 0.1 0.1 \
  sprint-n2.jpg > sprint-n2.txt

mpirun -n 4 ./mpi 1024 1024 1000 -0.75 0.1 0.1 \
  sprint-n4.jpg > sprint-n4.txt
```

### 9.4 Eksekusi Empat Node Docker

Pastikan Docker Engine aktif. Seluruh lingkungan multinode dapat dibuat dan
diuji dengan satu perintah dari root repositori:

```bash
./open_mpi/docker-cluster.sh benchmark
```

Skrip membangun image `tucil1-mpi:local`, membuat private bridge, menyalakan
empat container, memverifikasi empat hostname unik, lalu menjalankan semua
tujuh test case. Konfigurasi node adalah:

| Container | Peran | CPU | RAM | IP private | Rank saat `-n 4` |
| --- | --- | ---: | ---: | --- | ---: |
| `mpi-node1` | master + output | 1 | 1 GiB | `172.28.0.11` | 0 |
| `mpi-node2` | worker | 1 | 1 GiB | `172.28.0.12` | 1 |
| `mpi-node3` | worker | 1 | 1 GiB | `172.28.0.13` | 2 |
| `mpi-node4` | worker | 1 | 1 GiB | `172.28.0.14` | 3 |

CPU setiap container dipin ke logical CPU berbeda. Hostfile
`docker/hostfile` menetapkan `slots=1 max_slots=1`, dan Open MPI memakai
`--map-by ppr:1:node`, sehingga tidak ada dua rank yang ditempatkan pada node
yang sama. Docker sudah membatasi CPU masing-masing container, maka MPI
memakai `--bind-to none` agar tidak mencoba melakukan memory binding di dalam
namespace container.

Ringkasan ditulis ke `output/benchmark-results-docker.csv`. Gambar dan stdout
setiap konfigurasi disimpan di `output/docker/<test-case>/` sebagai
`serial.jpg/.txt`, `mpi2.jpg/.txt`, dan `mpi4.jpg/.txt`. Setelah selesai,
hentikan dan hapus container serta network milik cluster dengan:

```bash
./open_mpi/docker-cluster.sh down
```

Image lokal tetap disimpan agar demo berikutnya tidak perlu mengunduh dan
memasang dependensi lagi.

### 9.5 Benchmark Lokal dan Demo

Dari direktori `open_mpi`, jalankan seluruh matriks benchmark lokal dengan:

```bash
./benchmark.sh output/benchmark-results.csv
```

Skrip demo menjalankan `sprint` dengan dua proses dan `chaos` dengan empat
proses:

```bash
./demo.sh
```
