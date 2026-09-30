CXX          := g++
OPENCV_FLAGS := $(shell pkg-config --cflags --libs opencv4)

SRC     := avx2.cpp
HEADERS := $(wildcard include/*.h)
TARGET  := avx2

W  := 5
H  := 3
K  := 100
CR := -0.75
CI := 0.1
VW := 0.1
OUTDIR := output

all: $(TARGET)

$(TARGET): $(SRC) $(HEADERS)
	$(CXX) -mavx2 $(SRC) -o $(TARGET) $(OPENCV_FLAGS)

run: $(TARGET)
	mkdir -p $(OUTDIR)
	./$(TARGET) $(W) $(H) $(K) $(CR) $(CI) $(VW) $(OUTDIR)/out.jpg > $(OUTDIR)/out.txt

bench: $(TARGET)
	@test -x ./benchmark-avx2.sh || (echo "benchmark-avx2.sh will be provided in S3" && exit 1)
	./benchmark-avx2.sh

clean:
	rm -f $(TARGET) $(OUTDIR)/out.jpg $(OUTDIR)/out.txt

.PHONY: all run bench clean
