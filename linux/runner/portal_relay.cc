#include "portal_relay.h"

#include <fcntl.h>
#include <gio/gio.h>
#include <poll.h>
#include <unistd.h>

#include <cerrno>
#include <cstring>

namespace {

constexpr char kChannelName[] = "com.keevault.keevault/portal_relay";
constexpr char kBusVariable[] = "DBUS_SESSION_BUS_ADDRESS";
constexpr int kStartTimeoutMs = 3000;

// The relay's address, or null. Never freed: it lives as long as the process.
gchar* g_relay_address = nullptr;

// Reads the line the relay prints once it accepts connections. Null when it does not within the time limit.
gchar* read_address(int fd) {
  g_autoptr(GString) line = g_string_new(nullptr);
  const gint64 deadline = g_get_monotonic_time() / 1000 + kStartTimeoutMs;
  while (line->len < 256) {
    const gint64 left = deadline - g_get_monotonic_time() / 1000;
    pollfd wait = {fd, POLLIN, 0};
    if (left <= 0) return nullptr;
    int ready = poll(&wait, 1, static_cast<int>(left));
    if (ready < 0 && errno == EINTR) continue;
    if (ready <= 0) return nullptr;
    char c;
    if (read(fd, &c, 1) != 1) return nullptr;
    if (c == '\n') {
      return g_str_has_prefix(line->str, "unix:abstract=")
                 ? g_strdup(line->str)
                 : nullptr;
    }
    g_string_append_c(line, c);
  }
  return nullptr;
}

gchar* start_relay() {
  g_autofree gchar* self = g_file_read_link("/proc/self/exe", nullptr);
  if (self == nullptr) return nullptr;
  g_autofree gchar* directory = g_path_get_dirname(self);
  g_autofree gchar* program =
      g_build_filename(directory, "lib", "kv_portal_relay", nullptr);
  gchar* argv[] = {program, nullptr};
  gint to_relay = -1;
  gint from_relay = -1;
  g_autoptr(GError) error = nullptr;
  // CLOEXEC_PIPES: a program started later must not inherit [to_relay], or the relay would outlive this process.
  if (!g_spawn_async_with_pipes(
          nullptr, argv, nullptr,
          static_cast<GSpawnFlags>(G_SPAWN_CLOEXEC_PIPES |
                                   G_SPAWN_DO_NOT_REAP_CHILD),
          nullptr, nullptr, nullptr, &to_relay, &from_relay, nullptr, &error)) {
    return nullptr;
  }
  gchar* address = read_address(from_relay);
  close(from_relay);
  // Closing it ends the relay. Otherwise it stays open until this process ends.
  if (address == nullptr) close(to_relay);
  return address;
}

void method_call_cb(FlMethodChannel*, FlMethodCall* method_call, gpointer) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(method_call), "address") == 0) {
    g_autoptr(FlValue) address = g_relay_address == nullptr
                                     ? fl_value_new_null()
                                     : fl_value_new_string(g_relay_address);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(address));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

}  // namespace

void portal_relay_start() {
  g_relay_address = start_relay();
  if (g_relay_address == nullptr) {
    g_warning("The portal relay did not start. File dialogs will not work.");
    return;
  }
  // GLib keeps one session bus connection per process, opened from this variable on first use. GTK, GApplication, the
  // Flutter engine and the plugins all share it. The variable is put back at once, because programs that Kee Vault opens
  // (a browser, for example) inherit it, and Dart reads it too.
  g_autofree gchar* original = g_strdup(g_getenv(kBusVariable));
  g_setenv(kBusVariable, g_relay_address, TRUE);
  g_autoptr(GError) error = nullptr;
  // Not released, so that it stays the shared connection.
  GDBusConnection* connection =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (original != nullptr) {
    g_setenv(kBusVariable, original, TRUE);
  } else {
    g_unsetenv(kBusVariable);
  }
  if (connection == nullptr) {
    g_warning("No session bus connection through the portal relay: %s",
              error->message);
    return;
  }
  // By default GLib ends the process when this connection closes. The relay ending must not lose unsaved changes.
  g_dbus_connection_set_exit_on_close(connection, FALSE);
}

void portal_relay_register(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel =
      fl_method_channel_new(messenger, kChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, method_call_cb, nullptr,
                                            nullptr);
}
