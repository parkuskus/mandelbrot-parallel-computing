CXX      := g++
CXXFLAGS := -fopenmp $(shell pkg-config --cflags opencv4)
LDLIBS   := $(shell pkg-config --libs opencv4)

SRC     := mp.cpp
HEADERS := $(wildcard include/*.h)
TARGET  := mp

W := 800
H := 600
K := 500
CR := -0.75
CI := 0.1
VW := 0.1
OUTDIR := output

all: $(TARGET)

$(TARGET): $(SRC) $(HEADERS)
	$(CXX) $(SRC) -o $(TARGET) $(CXXFLAGS) $(LDLIBS)

run: $(TARGET)
	mkdir -p $(OUTDIR)
	./$(TARGET) $(W) $(H) $(K) $(CR) $(CI) $(VW) $(OUTDIR)/out.jpg > $(OUTDIR)/out.txt

bench: $(TARGET)
	./benchmark-omp.sh

clean:
	rm -f $(TARGET) $(OUTDIR)/out.jpg $(OUTDIR)/out.txt

.PHONY: all run bench clean
