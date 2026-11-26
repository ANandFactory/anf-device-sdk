cmake_minimum_required(VERSION 3.13)

if(ESP_PLATFORM)
    # ESP-IDF component mode
    idf_component_register(
        SRCS "src/frame.c" "src/session.c" "src/hello.c" "src/ack.c" "src/json_util.c"
        INCLUDE_DIRS "include" "src"
    )
else()
    # Standalone or Zephyr module
    project(anf-device-sdk C)

    add_library(anf_device_sdk
        src/frame.c
        src/session.c
        src/hello.c
        src/ack.c
        src/json_util.c
    )
    target_include_directories(anf_device_sdk PUBLIC include PRIVATE src)

    # Host test binary
    if(NOT CMAKE_CROSSCOMPILING)
        add_executable(anf_test tests/test_frame.c)
        target_link_libraries(anf_test anf_device_sdk)
    endif()
endif()
