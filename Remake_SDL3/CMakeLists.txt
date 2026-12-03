# Lemmings (1991) - SDL3 desktop remake
cmake_minimum_required(VERSION 3.16)
project(lemmings C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release)
endif()

option(LEM_FETCH_SDL "Download and build SDL3 if it isn't installed" ON)
set(LEM_VERSION "dev" CACHE STRING "The version the game says it is (--version)")

# the game itself: no SDL in it
add_library(lemcore STATIC
    src/core/dat.c src/core/pklite.c src/core/data.c src/core/level.c
    src/core/game.c src/core/control.c src/core/sound.c src/core/results.c src/core/files.c)
if(MSVC)
    target_compile_options(lemcore PRIVATE /W3)
    target_compile_definitions(lemcore PRIVATE _CRT_SECURE_NO_WARNINGS)
else()
    target_compile_options(lemcore PRIVATE -Wall -Wextra)
endif()

# the checks' runner: the game with no window
add_executable(lemrun tools/lemrun.c)
target_link_libraries(lemrun lemcore)
add_executable(lemlevel tools/lemlevel.c)
target_link_libraries(lemlevel lemcore)
add_library(lemaudio STATIC src/audio/audio.c src/audio/sn76496.c third_party/nuked-opl3/opl3.c)
target_link_libraries(lemaudio lemcore)
add_executable(lemwav tools/lemwav.c)
target_link_libraries(lemwav lemaudio)
add_executable(lemcode tools/lemcode.c)
target_link_libraries(lemcode lemcore)
add_executable(lemsnd tools/lemsnd.c)
target_link_libraries(lemsnd lemcore)

# the game
find_package(SDL3 CONFIG QUIET)
if(NOT SDL3_FOUND AND LEM_FETCH_SDL)
    include(FetchContent)
    FetchContent_Declare(SDL3
        GIT_REPOSITORY https://github.com/libsdl-org/SDL.git
        GIT_TAG release-3.2.26
        GIT_SHALLOW TRUE)
    set(SDL_SHARED OFF CACHE BOOL "" FORCE)
    set(SDL_STATIC ON CACHE BOOL "" FORCE)
    set(SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
    FetchContent_MakeAvailable(SDL3)
endif()
if(TARGET SDL3::SDL3)
    # macOS: the app's icon, copied into lemmings.app/Contents/Resources
    set(LEM_ICON ${CMAKE_CURRENT_SOURCE_DIR}/AppIcon.icns)
    set_source_files_properties(${LEM_ICON} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
    add_executable(lemmings WIN32 MACOSX_BUNDLE src/app/main.c src/app/render.c src/app/menus.c ${LEM_ICON})
    target_link_libraries(lemmings lemaudio lemcore SDL3::SDL3)
    target_compile_definitions(lemmings PRIVATE LEM_VERSION="${LEM_VERSION}")
    set_target_properties(lemmings PROPERTIES
        MACOSX_BUNDLE_BUNDLE_NAME "Lemmings"
        MACOSX_BUNDLE_ICON_FILE "AppIcon.icns"
        MACOSX_BUNDLE_GUI_IDENTIFIER "com.retro.lemmings-sdl3"
        MACOSX_BUNDLE_BUNDLE_VERSION "${LEM_VERSION}"
        MACOSX_BUNDLE_SHORT_VERSION_STRING "${LEM_VERSION}")
else()
    message(WARNING "SDL3 not found: only the checks' tools are built")
endif()
add_executable(lemshot tools/lemshot.c src/app/render.c src/app/menus.c)
target_link_libraries(lemshot lemcore)
