cmake_minimum_required(VERSION 3.22.1)
project(paten)

add_library(paten SHARED paten.cpp)

target_compile_options(paten PRIVATE
    -O2
    -fvisibility=hidden
    -ffunction-sections
    -fdata-sections
)

target_link_options(paten PRIVATE
    -Wl,--gc-sections
    -Wl,--exclude-libs,ALL
)
