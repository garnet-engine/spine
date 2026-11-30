CXX ?= c++
CXXFLAGS ?= -O2 -std=c++11 -fPIC -fno-rtti
AR ?= ar
SOURCES = bridge.cpp $(wildcard vendor/spine-cpp/src/spine/*.cpp)
HEADERS = $(wildcard vendor/spine-cpp/include/spine/*.h)
OBJECTS = $(SOURCES:.cpp=.o)
all: libgarnet-spine.a
libgarnet-spine.a: $(OBJECTS)
	$(AR) rcs $@ $^
%.o: %.cpp $(HEADERS)
	$(CXX) $(CXXFLAGS) -Ivendor/spine-cpp/include -c $< -o $@
.PHONY: all
