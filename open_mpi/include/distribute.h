#pragma once
// S2 Jason: kontrak pembagian baris antar rank. IMPLEMENTASI MILIK S2.
// Aturan: blok contiguous seimbang; sisa h % size disebar ke rank kecil.
//   base = h / size; rem = h % size;
//   start = rank*base + min(rank, rem); count = base + (rank < rem);
// S1 tidak memakai file ini. S3 memakai getRowRange() untuk recvcounts/displs.

struct RowRange { int start, end; };  // [start, end)

inline int imin(int a, int b) { return a < b ? a : b; }

// DoD: sum(count)==h utk -n 2/3/4; h=7,size=4 -> 2,2,2,1.
inline RowRange getRowRange(int h, int rank, int size) {
    int base  = h / size;
    int rem   = h % size;
    int start = rank * base + imin(rank, rem);
    int count = base + (rank < rem ? 1 : 0);
    return RowRange{start, start + count};
}
