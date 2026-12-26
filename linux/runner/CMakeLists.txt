cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "portal_relay.cc"
  "process_hardening.cc"
  "secure_clipboard.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")
add_definitions(-DAPPLICATION_TITLE="${APPLICATION_TITLE}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# The process that talks to the desktop portal for the protected app (see portal_relay_main.cc). A program of its own, so
# that it loads neither Flutter nor GTK. Installed into the bundle's lib/ directory.
find_package(Threads REQUIRED)
pkg_check_modules(GIO REQUIRED IMPORTED_TARGET gio-2.0)
add_executable(kv_portal_relay "portal_relay_main.cc")
apply_standard_settings(kv_portal_relay)
target_link_libraries(kv_portal_relay PRIVATE PkgConfig::GIO Threads::Threads)
