// kv_portal_relay: stands between Kee Vault and the session bus.
//
// Kee Vault protects its memory with PR_SET_DUMPABLE (process_hardening.cc). That also hides /proc/<pid>/root, which
// xdg-desktop-portal opens to find out who is calling, so it refuses a protected process: no file dialogs, and Flutter
// does not learn the desktop's dark mode, text size or clock format. The bus reports the process that opened the
// connection, so when this program opens it, the portal sees this program: an ordinary one that holds no secrets.
//
// It copies bytes (and any file descriptors sent with them) and does not look at them. Everything that passes through is
// session bus traffic, which other programs of the same user can watch anyway. Vault data must never be sent this way.
//
// Started by portal_relay.cc. Prints its address on standard output, serves only the process that started it, and exits
// when that process closes our standard input, which also happens however it ends.

#include <fcntl.h>
#include <gio/gio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <cerrno>
#include <csignal>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <memory>
#include <thread>

namespace {

constexpr size_t kChunk = 64 * 1024;
// The kernel's limit on descriptors in one message (SCM_MAX_FD).
constexpr size_t kMaxFds = 253;

// Sends all of [data], with [fds] attached to its first byte.
bool send_all(int to, const char* data, size_t length, const int* fds,
              size_t fd_count) {
  alignas(cmsghdr) char control[CMSG_SPACE(sizeof(int) * kMaxFds)];
  while (length > 0) {
    iovec part = {const_cast<char*>(data), length};
    msghdr message = {};
    message.msg_iov = &part;
    message.msg_iovlen = 1;
    if (fd_count > 0) {
      memset(control, 0, sizeof(control));
      message.msg_control = control;
      message.msg_controllen = CMSG_SPACE(sizeof(int) * fd_count);
      cmsghdr* header = CMSG_FIRSTHDR(&message);
      header->cmsg_level = SOL_SOCKET;
      header->cmsg_type = SCM_RIGHTS;
      header->cmsg_len = CMSG_LEN(sizeof(int) * fd_count);
      memcpy(CMSG_DATA(header), fds, sizeof(int) * fd_count);
    }
    ssize_t sent = sendmsg(to, &message, MSG_NOSIGNAL);
    if (sent < 0 && errno == EINTR) continue;
    if (sent <= 0) return false;
    data += sent;
    length -= static_cast<size_t>(sent);
    fd_count = 0;
  }
  return true;
}

// Copies from [from] to [to] until either end closes, then closes both directions so that the other copy ends too.
void copy(int from, int to) {
  auto buffer = std::make_unique<char[]>(kChunk);
  alignas(cmsghdr) char control[CMSG_SPACE(sizeof(int) * kMaxFds)];
  for (;;) {
    iovec part = {buffer.get(), kChunk};
    msghdr message = {};
    message.msg_iov = &part;
    message.msg_iovlen = 1;
    message.msg_control = control;
    message.msg_controllen = sizeof(control);
    ssize_t received = recvmsg(from, &message, MSG_CMSG_CLOEXEC);
    if (received < 0 && errno == EINTR) continue;
    if (received <= 0) break;

    int fds[kMaxFds];
    size_t fd_count = 0;
    for (cmsghdr* header = CMSG_FIRSTHDR(&message); header != nullptr;
         header = CMSG_NXTHDR(&message, header)) {
      if (header->cmsg_level != SOL_SOCKET || header->cmsg_type != SCM_RIGHTS) {
        continue;
      }
      size_t count = (header->cmsg_len - CMSG_LEN(0)) / sizeof(int);
      for (size_t i = 0; i < count && fd_count < kMaxFds; i++) {
        memcpy(&fds[fd_count++], CMSG_DATA(header) + i * sizeof(int),
               sizeof(int));
      }
    }
    bool sent = send_all(to, buffer.get(), static_cast<size_t>(received), fds,
                         fd_count);
    for (size_t i = 0; i < fd_count; i++) close(fds[i]);
    if (!sent) break;
  }
  shutdown(from, SHUT_RDWR);
  shutdown(to, SHUT_RDWR);
}

// Connects [client] to the session bus and copies both ways until one side closes.
void serve(int client, const char* bus_address) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GIOStream) stream =
      g_dbus_address_get_stream_sync(bus_address, nullptr, nullptr, &error);
  if (stream == nullptr || !G_IS_SOCKET_CONNECTION(stream)) {
    g_printerr("kv_portal_relay: no session bus connection\n");
    close(client);
    return;
  }
  GSocket* socket = g_socket_connection_get_socket(G_SOCKET_CONNECTION(stream));
  // GLib makes its sockets non-blocking.
  int bus = dup(g_socket_get_fd(socket));
  int flags = bus < 0 ? -1 : fcntl(bus, F_GETFL);
  if (flags < 0 || fcntl(bus, F_SETFL, flags & ~O_NONBLOCK) != 0) {
    if (bus >= 0) close(bus);
    close(client);
    return;
  }
  std::thread upstream(copy, client, bus);
  copy(bus, client);
  upstream.join();
  close(bus);
  close(client);
}

}  // namespace

int main() {
  const pid_t parent = getppid();
  signal(SIGPIPE, SIG_IGN);

  g_autoptr(GError) error = nullptr;
  g_autofree gchar* bus_address =
      g_dbus_address_get_for_bus_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (bus_address == nullptr) {
    g_printerr("kv_portal_relay: no session bus\n");
    return 1;
  }

  // Binding with no name makes the kernel choose an unused abstract one. Unlike a socket file, nobody can put another
  // socket in its place while this process runs.
  int listener = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  sockaddr_un address = {};
  address.sun_family = AF_UNIX;
  socklen_t length = sizeof(sa_family_t);
  if (listener < 0 ||
      bind(listener, reinterpret_cast<sockaddr*>(&address), length) != 0 ||
      listen(listener, 8) != 0) {
    return 1;
  }
  length = sizeof(address);
  if (getsockname(listener, reinterpret_cast<sockaddr*>(&address), &length) !=
      0) {
    return 1;
  }
  const int name_length =
      static_cast<int>(length - offsetof(sockaddr_un, sun_path)) - 1;
  if (name_length <= 0) return 1;
  printf("unix:abstract=%.*s\n", name_length, address.sun_path + 1);
  fflush(stdout);

  std::thread([] {
    char byte;
    for (;;) {
      ssize_t n = read(STDIN_FILENO, &byte, 1);
      if (n == 0 || (n < 0 && errno != EINTR)) _exit(0);
    }
  }).detach();

  for (;;) {
    int client = accept4(listener, nullptr, nullptr, SOCK_CLOEXEC);
    if (client < 0) {
      if (errno == EINTR || errno == ECONNABORTED) continue;
      return 1;
    }
    // An abstract socket has no permissions, so check who is calling.
    ucred peer = {};
    socklen_t peer_length = sizeof(peer);
    if (getsockopt(client, SOL_SOCKET, SO_PEERCRED, &peer, &peer_length) != 0 ||
        peer.pid != parent || peer.uid != getuid()) {
      close(client);
      continue;
    }
    std::thread(serve, client, bus_address).detach();
  }
}
