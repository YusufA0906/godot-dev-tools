cmake_minimum_required(VERSION 3.17)

# The Cinema add-on's motion-blur Movie Maker writer (CinemaFrameWriter), a
# small GDExtension of its own. Build: build.ps1 (next to this file), which
# puts the DLLs in ../bin. GODOT_CPP_DIR: a godot-cpp checkout (4.7 API or
# later), e.g. https://github.com/godotengine/godot-cpp.
set(GODOT_CPP_DIR "" CACHE PATH "godot-cpp source folder")
if(NOT GODOT_CPP_DIR)
	message(FATAL_ERROR "Set GODOT_CPP_DIR to a godot-cpp checkout")
endif()
set(GODOTCPP_API_VERSION "4.7" CACHE STRING "" FORCE)
project(cinema_blur LANGUAGES CXX)
add_subdirectory(${GODOT_CPP_DIR} godot-cpp)

add_library(cinema_blur SHARED
	src/register_cinema.cpp
	src/cinema_frame_writer.cpp)
target_link_libraries(cinema_blur PRIVATE godot-cpp)
get_target_property(GODOTCPP_SUFFIX godot-cpp GODOTCPP_SUFFIX)
target_compile_options(cinema_blur PRIVATE $<$<CXX_COMPILER_ID:MSVC>:/W3>)
set_target_properties(cinema_blur PROPERTIES
	CXX_STANDARD 17
	OUTPUT_NAME "cinema_blur${GODOTCPP_SUFFIX}"
	PREFIX ""
	RUNTIME_OUTPUT_DIRECTORY "$<1:${CMAKE_SOURCE_DIR}/../bin>"
	LIBRARY_OUTPUT_DIRECTORY "$<1:${CMAKE_SOURCE_DIR}/../bin>")
