# Builds llama.cpp from a separate source folder and the comparison program of
# verify/gguf.ps1. llama.cpp is never a dependency of GlyphRaft. See docs/gguf-verification.md.
cmake_minimum_required(VERSION 3.14)
project(glyphraft_gguf_check C CXX)

set(LLAMA_CPP "" CACHE PATH "llama.cpp source folder at the revision in docs/gguf-verification.md")
if(NOT EXISTS "${LLAMA_CPP}/include/llama.h")
    message(FATAL_ERROR "Set LLAMA_CPP to a llama.cpp source folder")
endif()

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON ON CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS ON CACHE BOOL "" FORCE)
set(LLAMA_CURL OFF CACHE BOOL "" FORCE)
set(LLAMA_OPENSSL OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
# GPU backends stay off unless the build asks for them: -DGGML_CUDA=ON, -DGGML_VULKAN=ON or -DGGML_METAL=ON.
set(GGML_METAL OFF CACHE BOOL "")
set(GGML_BLAS OFF CACHE BOOL "" FORCE)
set(GGML_CUDA OFF CACHE BOOL "")
set(GGML_ACCELERATE OFF CACHE BOOL "" FORCE)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
endif()
add_subdirectory("${LLAMA_CPP}" llama.cpp)

add_executable(llama_logits llama_logits.cpp)
target_link_libraries(llama_logits PRIVATE llama)
