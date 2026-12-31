# SPDX-License-Identifier: GPL-3.0-or-later
# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(palinsestra LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "palinsestra")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd4100)
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# libmpv e ANGLE sono programmi di altri: non stanno nel repository, si scaricano una volta sola dai siti di
# origine in third_party/ (stesso elenco e stessi sha256 di tools/deps.sh). media_kit salta il suo download se
# trova già gli archivi, con l'MD5 giusto, nella cartella di build.
set(THIRD_PARTY "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party")
file(STRINGS "${THIRD_PARTY}/deps.tsv" PREBUILT_ROWS REGEX "^windows\t(media_kit|libmpv)/")
foreach(ROW IN LISTS PREBUILT_ROWS)
  string(REPLACE "\t" ";" ROW "${ROW}")
  list(GET ROW 1 PREBUILT_FILE)
  list(GET ROW 2 PREBUILT_SHA256)
  list(GET ROW 3 PREBUILT_URL)
  if(EXISTS "${THIRD_PARTY}/${PREBUILT_FILE}")
    file(SHA256 "${THIRD_PARTY}/${PREBUILT_FILE}" PREBUILT_FOUND)
    if(PREBUILT_FOUND STREQUAL PREBUILT_SHA256)
      continue()
    endif()
  endif()
  message(STATUS "Scarico ${PREBUILT_FILE}")
  # In un file a parte: un download interrotto non deve sembrare buono.
  set(PREBUILT_PART "${CMAKE_BINARY_DIR}/prebuilt.part")
  foreach(TRY RANGE 1 3)
    file(DOWNLOAD "${PREBUILT_URL}" "${PREBUILT_PART}" STATUS PREBUILT_STATUS INACTIVITY_TIMEOUT 60)
    file(SHA256 "${PREBUILT_PART}" PREBUILT_FOUND)
    if(PREBUILT_FOUND STREQUAL PREBUILT_SHA256)
      break()
    endif()
  endforeach()
  if(NOT PREBUILT_FOUND STREQUAL PREBUILT_SHA256)
    message(FATAL_ERROR "Download non riuscito, o file diverso da quello atteso: ${PREBUILT_URL} (${PREBUILT_STATUS})")
  endif()
  get_filename_component(PREBUILT_DIR "${THIRD_PARTY}/${PREBUILT_FILE}" DIRECTORY)
  file(MAKE_DIRECTORY "${PREBUILT_DIR}")
  file(COPY_FILE "${PREBUILT_PART}" "${THIRD_PARTY}/${PREBUILT_FILE}")
  file(REMOVE "${PREBUILT_PART}")
endforeach()
file(COPY
  "${THIRD_PARTY}/media_kit/windows/mpv-dev-x86_64-20230924-git-652a1dd.7z"
  "${THIRD_PARTY}/media_kit/windows/ANGLE.7z"
  DESTINATION "${CMAKE_BINARY_DIR}")

# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)

# d3dcompiler_47.dll (di ANGLE, via media_kit) è un binario proprietario Microsoft: non lo mettiamo nel
# pacchetto. ANGLE lo carica dal sistema, dove è presente da Windows 8.1 (Flutter richiede Windows 10+).
list(FILTER PLUGIN_BUNDLED_LIBRARIES EXCLUDE REGEX "d3dcompiler_47\\.dll$")

# La libmpv di media_kit è compilata senza i filtri audio e senza il passaggio diretto di Dolby e DTS: nel
# pacchetto va quella completa (GPL-3.0). I plugin si compilano ancora con la loro: le funzioni che usano ci sono
# tutte. Senza vulkan-1.dll accanto non si carica: arriva con ANGLE, e si controlla qui sotto.
set(FULL_LIBMPV "mpv-dev-x86_64-20261108-git-55d3feb45c")
set(FULL_LIBMPV_DIR "${CMAKE_BINARY_DIR}/${FULL_LIBMPV}")
if(NOT EXISTS "${FULL_LIBMPV_DIR}/ok")
  file(ARCHIVE_EXTRACT
    INPUT "${THIRD_PARTY}/libmpv/windows/${FULL_LIBMPV}.7z"
    DESTINATION "${FULL_LIBMPV_DIR}"
    PATTERNS "libmpv-2.dll")
  if(NOT EXISTS "${FULL_LIBMPV_DIR}/libmpv-2.dll")
    message(FATAL_ERROR "libmpv-2.dll non trovata in ${FULL_LIBMPV}.7z")
  endif()
  file(WRITE "${FULL_LIBMPV_DIR}/ok" "")
endif()
list(TRANSFORM PLUGIN_BUNDLED_LIBRARIES
  REPLACE "^.*/libmpv-2\\.dll$" "${FULL_LIBMPV_DIR}/libmpv-2.dll")
if(NOT "${FULL_LIBMPV_DIR}/libmpv-2.dll" IN_LIST PLUGIN_BUNDLED_LIBRARIES)
  message(FATAL_ERROR "media_kit non distribuisce più libmpv-2.dll: rivedere app/windows/CMakeLists.txt")
endif()
if(NOT PLUGIN_BUNDLED_LIBRARIES MATCHES "vulkan-1\\.dll")
  message(FATAL_ERROR "Manca vulkan-1.dll, che serve a libmpv: rivedere app/windows/CMakeLists.txt")
endif()


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

# Caricatore di WebView2 (lettore dei canali protetti, vedi runner/drm_view.cpp).
install(FILES "${THIRD_PARTY}/webview2/WebView2Loader.dll"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the hook/build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
