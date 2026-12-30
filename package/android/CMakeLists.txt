cmake_minimum_required(VERSION 3.9.0)
project(PhotoCrop)

set(CMAKE_VERBOSE_MAKEFILE ON)
set(CMAKE_CXX_STANDARD 20)

add_library(PhotoCrop SHARED src/main/cpp/cpp-adapter.cpp)
include(${CMAKE_SOURCE_DIR}/../nitrogen/generated/android/PhotoCrop+autolinking.cmake)
include_directories("src/main/cpp")

find_library(LOG_LIB log)
target_link_libraries(PhotoCrop ${LOG_LIB} android)
