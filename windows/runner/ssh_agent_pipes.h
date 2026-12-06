// UNVERIFIED: written on Linux, not yet built on Windows

#ifndef RUNNER_SSH_AGENT_PIPES_H_
#define RUNNER_SSH_AGENT_PIPES_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include <windows.h>

// The com.keevault.keevault/ssh_agent method channel: the Windows named-pipe
// transports of the SSH agent (see lib/ssh_agent/transport/windows_channel.dart
// for the protocol).
//
// Pipes: the private pipe \\.\pipe\keevault.<user>.ssh-agent<suffix>, and the
// OpenSSH pipe \\.\pipe\openssh-ssh-agent when it is free. Each pipe has a
// protected DACL that grants only the current user's SID, FILE_FLAG_FIRST_PIPE_INSTANCE
// on the first instance, and PIPE_REJECT_REMOTE_CLIENTS.
//
// Native code only frames messages: a frame is a 4-byte big-endian length and a
// body of at most 256 KiB. Each complete frame, prefix included, goes to Dart as
// a `data` call. Dart's `send` writes the bytes back as they are. If Dart does
// not answer a frame within 60 s, native writes FAILURE (00 00 00 01 05) itself
// and drops Dart's late reply.
//
// The Pageant named pipe (\\.\pipe\pageant.<user>.<hex>, the PuTTY name) is a third pipe served by the same accept
// and connection code. The Pageant WM_COPYDATA window (pageant_window.cpp) runs on its own thread; each request it
// receives is a pseudo-connection here (connected, data, disconnected) with no pipe, and its reply is written back by
// the window thread. Both are started by the same `start` call and are off unless Dart asks for them.
//
// Threads: one accept thread per pipe and one worker thread per connection. The
// platform thread never waits on a pipe. Native-to-Dart calls are queued and
// delivered on the platform thread after a window message (kWakeMessage) wakes it.
// State shared with the accept and connection threads. Defined in ssh_agent_pipes.cpp.
struct SshAgentPipesState;

class SshAgentPipes {
 public:
  SshAgentPipes(flutter::BinaryMessenger* messenger, HWND window);
  ~SshAgentPipes();

  // Call from the window procedure for every message. Delivers queued events
  // when the message is the one this class posts. The message is always still
  // handled by the caller.
  void OnWindowMessage(UINT message);

 private:
  void HandleCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                      result);

  std::shared_ptr<SshAgentPipesState> shared_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_SSH_AGENT_PIPES_H_
