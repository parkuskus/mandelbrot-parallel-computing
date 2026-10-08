The serial folder contains two baselines.

- `serial.cpp` preserves the original viewport mapping, where the imaginary coordinate uses `cI + vW / 2.0 + ((y + 0.5) / h) * vH`.
- `serial_corrected.cpp` uses the revised mapping, where the imaginary coordinate uses `cI + vH / 2.0 + ((y + 0.5) / h) * vH`.

Use `serial_corrected.cpp` to compare with the Open MPI, OpenMP, and AVX2 implementations, which use the revised formula. `serial.cpp` remains available as the original baseline.

Compile either baseline from the repository root with:

```sh
g++ serial/serial.cpp -o serial `pkg-config --cflags --libs opencv4`
g++ serial/serial_corrected.cpp -o serial_corrected `pkg-config --cflags --libs opencv4`
```

Run using the same seven arguments as the parallel programs:

```sh
./serial_corrected <w> <h> <k> <cR> <cI> <vW> <output.jpg> > <output.txt>
```
