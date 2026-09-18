# S1: `make` = compile. Linux/WSL/VM (sesuai spek). Butuh: libopencv-dev + openmpi.
# ponytail: wildcard header biar S2/S3 (distribute.h/gather.h) otomatis kepakai tanpa edit Makefile

CXX      := mpic++
CXXFLAGS := -Iinclude $(shell pkg-config --cflags opencv4)
LDLIBS   := $(shell pkg-config --libs opencv4)

SRC     := mpi.cpp
HEADERS := $(wildcard include/*.h)
TARGET  := mpi

# small smoke test (DoD S1): bentuk fraktal harus sama dengan serial
W := 800
H := 600
K := 500
CR := -0.75
CI := 0.1
VW := 0.1
NP ?= 2
OUTDIR := output

all: $(TARGET)

$(TARGET): $(SRC) $(HEADERS)
	$(CXX) $(SRC) -o $(TARGET) $(CXXFLAGS) $(LDLIBS)

run: $(TARGET)
	mkdir -p $(OUTDIR)
	mpirun -n $(NP) ./$(TARGET) $(W) $(H) $(K) $(CR) $(CI) $(VW) $(OUTDIR)/out.jpg > $(OUTDIR)/out.txt

clean:
	rm -f $(TARGET) $(OUTDIR)/out.jpg $(OUTDIR)/out.txt

.PHONY: all run clean
