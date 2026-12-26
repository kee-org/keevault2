#ifndef RUNNER_PROCESS_HARDENING_H_
#define RUNNER_PROCESS_HARDENING_H_

// Stops other programs of the same user from reading this process: /proc/<pid>/mem, environ, maps and others are denied,
// a debugger cannot attach, and no core dump is written. Root is not stopped. Returns false when it failed; the Dart
// code checks for itself before it keeps any credentials (lib/credentials/quick_unlock/protected_memory_io.dart).
//
// It cannot stop a program that starts Kee Vault itself with code of its own loaded into it (LD_PRELOAD).
bool process_hardening_apply();

#endif  // RUNNER_PROCESS_HARDENING_H_
