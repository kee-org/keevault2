#include "my_application.h"
#include "portal_relay.h"
#include "process_hardening.h"

int main(int argc, char** argv) {
#ifdef NDEBUG
  // Not in debug builds, where a debugger has to attach. First of all, before there is anything to protect.
  if (process_hardening_apply()) {
    portal_relay_start();
  }
#endif
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
