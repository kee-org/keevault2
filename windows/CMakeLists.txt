# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(keevault LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "keevault")

# Stage identity (spec 9.2): production has no suffix, beta is ".beta" / " (beta)", dev is ".dev" / " (dev)".
# tool/build_desktop.sh sets these variables (and the matching --dart-define values). They are read when CMake configures,
# so a build directory configured for another stage must be deleted first (CI does clean builds; the script does it too).
# The suffixes end up in runner/stage_identity.h: the product name in Runner.rc (which also decides the per-user data
# folder, because path_provider derives it from the executable's company and product names), the window title, and the
# single-instance mutex name.
set(KEEVAULT_ID_SUFFIX "$ENV{KEEVAULT_ID_SUFFIX}")
set(KEEVAULT_NAME_SUFFIX "$ENV{KEEVAULT_NAME_SUFFIX}")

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
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")

# Native SSH signer (native/kv_ssh_crypto, stage 4D). UNVERIFIED: written on Linux, not yet built on Windows (see
# reports/ssh_agent_manual_checks.md, 4D). Built with cargo for the MSVC target and installed next to the executable,
# where the app looks for kv_ssh_crypto.dll. Cargo is found through CARGO, then the rustup default location, then PATH.
# If it is not found, this prints a warning and the app still builds: at startup it falls back to the Dart signer.
set(KV_SSH_CRYPTO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../native/kv_ssh_crypto")
set(KV_SSH_CRYPTO_TARGET_DIR "${CMAKE_BINARY_DIR}/kv_ssh_crypto")
set(KV_SSH_CRYPTO_LIBRARY "${KV_SSH_CRYPTO_TARGET_DIR}/x86_64-pc-windows-msvc/release/kv_ssh_crypto.dll")
set(KV_SSH_CARGO "")
if(DEFINED ENV{CARGO} AND EXISTS "$ENV{CARGO}")
  set(KV_SSH_CARGO "$ENV{CARGO}")
elseif(EXISTS "$ENV{USERPROFILE}/.cargo/bin/cargo.exe")
  set(KV_SSH_CARGO "$ENV{USERPROFILE}/.cargo/bin/cargo.exe")
else()
  find_program(KV_SSH_CARGO_ON_PATH cargo)
  if(KV_SSH_CARGO_ON_PATH)
    set(KV_SSH_CARGO "${KV_SSH_CARGO_ON_PATH}")
  endif()
endif()
set(KV_SSH_CRYPTO_BUILT FALSE)
if(KV_SSH_CARGO)
  get_filename_component(KV_SSH_CARGO_DIR "${KV_SSH_CARGO}" DIRECTORY)
  add_custom_target(kv_ssh_crypto ALL
    COMMAND ${CMAKE_COMMAND} -E env "PATH=${KV_SSH_CARGO_DIR};$ENV{PATH}"
            "${KV_SSH_CARGO}" build --release --target x86_64-pc-windows-msvc
            --manifest-path "${KV_SSH_CRYPTO_DIR}/Cargo.toml"
            --target-dir "${KV_SSH_CRYPTO_TARGET_DIR}"
    WORKING_DIRECTORY "${KV_SSH_CRYPTO_DIR}"
    COMMENT "Building the native SSH signer (kv_ssh_crypto)"
    VERBATIM)
  set(KV_SSH_CRYPTO_BUILT TRUE)
else()
  message(WARNING "cargo was not found (set CARGO, or install Rust with rustup). The native SSH signer "
    "(kv_ssh_crypto) is not built; Kee Vault will use the Dart SSH signer.")
endif()


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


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

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# The native SSH signer DLL, next to the executable (UNVERIFIED, see above).
if(KV_SSH_CRYPTO_BUILT)
  install(FILES "${KV_SSH_CRYPTO_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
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
