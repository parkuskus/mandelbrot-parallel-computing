#pragma once
// S2 Jason: kontrak pembagian baris antar rank. IMPLEMENTASI MILIK S2.
// Aturan: blok contiguous seimbang; sisa h % size disebar ke rank kecil.
//   base = h / size; rem = h % size;
//   start = rank*base + min(rank, rem); count = base + (rank < rem);
// S1 tidak memakai file ini. S3 memakai getRowRange() untuk recvcounts/displs.

struct RowRange { int start, end; };  // [start, end)

inline int imin(int a, int b) { return a < b ? a : b; }

// TODO(S2): ganti body dengan rumus di atas; DoD: sum(count)==h utk -n 2/3/4.
inline RowRange getRowRange(int h, int rank, int size) {
    (void)h; (void)rank; (void)size;
    return RowRange{0, 0};  // stub S1: seluruh kerja di rank tunggal
}
