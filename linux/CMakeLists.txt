# Project-level configuration.
cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "keevault")

# Stage identity (spec 9.2), as for iOS: production has no suffix, beta is ".beta" / " (beta)", dev is ".dev" / " (dev)".
# tool/build_desktop.sh sets these environment variables (and the matching --dart-define values). They are read when CMake
# configures, so a build directory that was configured for another stage must be deleted first (the script does this).
set(KEEVAULT_ID_SUFFIX "$ENV{KEEVAULT_ID_SUFFIX}")
set(KEEVAULT_NAME_SUFFIX "$ENV{KEEVAULT_NAME_SUFFIX}")
# The unique GTK application identifier for this application. A different identifier per stage lets the stages run side
# by side; two instances of the same stage find each other through it (single instance). See:
# https://wiki.gnome.org/HowDoI/ChooseApplicationID
# The base of the id is in flatpak/app_id.txt, the one place that says it (shared with the Flatpak files). PROVISIONAL until V10 is settled.
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/../flatpak/app_id.txt" KEEVAULT_APP_ID_BASE LIMIT_COUNT 1)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/../flatpak/app_id.txt")
set(APPLICATION_ID "${KEEVAULT_APP_ID_BASE}${KEEVAULT_ID_SUFFIX}")
# The window title before the Dart code sets it
set(APPLICATION_TITLE "Kee Vault${KEEVAULT_NAME_SUFFIX}")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(SET CMP0063 NEW)

# Load bundled libraries from the lib/ directory relative to the binary.
set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")

# Root filesystem for cross-building.
if(FLUTTER_TARGET_PLATFORM_SYSROOT)
  set(CMAKE_SYSROOT ${FLUTTER_TARGET_PLATFORM_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
  set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
endif()

# Define build configuration options.
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Debug" CACHE
    STRING "Flutter build mode" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
    "Debug" "Profile" "Release")
endif()

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_14)
  target_compile_options(${TARGET} PRIVATE -Wall -Werror)
  target_compile_options(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
  target_compile_definitions(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# System-level dependencies.
find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)

# Native SSH signer (native/kv_ssh_crypto, stage 4D). Built with cargo on every build (cargo skips work that is already
# done) and installed into the bundle's lib/ directory next to the plugin libraries. Cargo is found through $CARGO, then
# $HOME/.cargo/bin/cargo, then PATH. If it is not found, this prints a warning and the app still builds: at startup it
# falls back to the Dart signer (lib/ssh_agent/crypto/ssh_signer_factory.dart).
set(KV_SSH_CRYPTO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../native/kv_ssh_crypto")
set(KV_SSH_CRYPTO_TARGET_DIR "${CMAKE_BINARY_DIR}/kv_ssh_crypto")
set(KV_SSH_CRYPTO_LIBRARY "${KV_SSH_CRYPTO_TARGET_DIR}/release/libkv_ssh_crypto.so")
set(KV_SSH_CARGO "")
if(DEFINED ENV{CARGO} AND EXISTS "$ENV{CARGO}")
  set(KV_SSH_CARGO "$ENV{CARGO}")
elseif(EXISTS "$ENV{HOME}/.cargo/bin/cargo")
  set(KV_SSH_CARGO "$ENV{HOME}/.cargo/bin/cargo")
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
    # cargo finds rustc next to itself through PATH, so the rustup bin directory goes first.
    COMMAND ${CMAKE_COMMAND} -E env "PATH=${KV_SSH_CARGO_DIR}:$ENV{PATH}"
            "${KV_SSH_CARGO}" build --release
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


# Only the install-generated bundle's copy of the executable will launch
# correctly, since the resources must in the right relative locations. To avoid
# people trying to run the unbundled copy, put it in a subdirectory instead of
# the default top-level location.
set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# By default, "installing" just makes a relocatable bundle in the build
# directory.
set(BUILD_BUNDLE_DIR "${PROJECT_BINARY_DIR}/bundle")
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

# Start with a clean build bundle directory every time.
install(CODE "
  file(REMOVE_RECURSE \"${BUILD_BUNDLE_DIR}/\")
  " COMPONENT Runtime)

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}/lib")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

foreach(bundled_library ${PLUGIN_BUNDLED_LIBRARIES})
  install(FILES "${bundled_library}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endforeach(bundled_library)

install(TARGETS kv_portal_relay RUNTIME DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

# The native SSH signer, when it was built (see above).
if(KV_SSH_CRYPTO_BUILT)
  install(FILES "${KV_SSH_CRYPTO_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/linux/")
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
if(NOT CMAKE_BUILD_TYPE MATCHES "Debug")
  install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
