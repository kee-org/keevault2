#include "process_hardening.h"

#include <sys/prctl.h>

bool process_hardening_apply() {
  // Also switches core dumps off. RLIMIT_CORE is left alone, because programs that Kee Vault opens would inherit it. This
  // flag they do not inherit: starting a program sets it again.
  return prctl(PR_SET_DUMPABLE, 0, 0, 0, 0) == 0;
}
