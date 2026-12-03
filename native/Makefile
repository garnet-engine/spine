SOURCES = bridge.cpp $(wildcard vendor/spine-cpp/src/spine/*.cpp)
HEADERS = $(wildcard vendor/spine-cpp/include/spine/*.h)
ifeq ($(OS),Windows_NT)
# Crystal on Windows links with MSVC's link.exe and the dynamic CRT, so build
# with cl.exe (from a Developer Command Prompt or vcvars). Options use the
# dash form so MSYS make does not rewrite them as paths.
OBJECTS = $(SOURCES:.cpp=.obj)
all: garnet-spine.lib
garnet-spine.lib: $(OBJECTS)
	lib -nologo -OUT:$@ $^
%.obj: %.cpp $(HEADERS)
	cl -nologo -O2 -std:c++14 -EHsc -GR- -MD -Ivendor/spine-cpp/include -c $< -Fo$@
clean:
	rm -f $(OBJECTS) garnet-spine.lib
else
CXX ?= c++
CXXFLAGS ?= -O2 -std=c++11 -fPIC -fno-rtti
AR ?= ar
OBJECTS = $(SOURCES:.cpp=.o)
all: libgarnet-spine.a
libgarnet-spine.a: $(OBJECTS)
	$(AR) rcs $@ $^
%.o: %.cpp $(HEADERS)
	$(CXX) $(CXXFLAGS) -Ivendor/spine-cpp/include -c $< -o $@
clean:
	rm -f $(OBJECTS) libgarnet-spine.a
endif
.PHONY: all clean
