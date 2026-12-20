cmake_minimum_required(VERSION 3.22.1)
project(proactiview_archive_core C)

add_library(vena_archive SHARED
    portable_archive_jni.c
    ../../../../core/archive/vena_archive_policy.c
)

target_include_directories(vena_archive PRIVATE
    ../../../../core/archive/include
)

target_compile_features(vena_archive PRIVATE c_std_11)
target_compile_options(vena_archive PRIVATE -Wall -Wextra -Werror)
