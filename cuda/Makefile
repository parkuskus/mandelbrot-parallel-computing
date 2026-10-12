NVCC         := nvcc
NVCCFLAGS    := --fmad=false
OPENCV_FLAGS := $(shell pkg-config --cflags --libs opencv4)

SRC     := cuda.cu
HEADERS := $(wildcard include/*.h include/*.cuh)
TARGET  := cuda

W  := 800
H  := 600
K  := 500
CR := -0.75
CI := 0.1
VW := 0.1
OUTDIR := output

all: $(TARGET)

$(TARGET): $(SRC) $(HEADERS)
	pkg-config --exists opencv4
	$(NVCC) $(NVCCFLAGS) $(SRC) -o $(TARGET) $(OPENCV_FLAGS)

run: $(TARGET)
	mkdir -p "$(OUTDIR)"
	./$(TARGET) $(W) $(H) $(K) $(CR) $(CI) $(VW) "$(OUTDIR)/out.jpg" > "$(OUTDIR)/out.txt"

# The full benchmark runner is supplied by S3.
bench: $(TARGET)
	bash ./benchmark-cuda.sh

verify:
	bash ./verify-release.sh

clean:
	rm -f $(TARGET)

.PHONY: all run bench verify clean
