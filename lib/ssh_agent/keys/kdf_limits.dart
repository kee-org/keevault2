/// Caps on the cost a key file may ask for. A key file comes from an attachment, an import or a sync, so its KDF
/// parameters are attacker-controlled. Every check here runs before the expensive work starts (plan decision D4).
library;

/// Largest bcrypt round count accepted in an OpenSSH key file. OpenSSH's own limit (`MAX_KDF_ROUNDS`, 1 << 20).
const int sshBcryptMaxRounds = 1 << 20;

/// Round count written by Kee Vault when it creates an encrypted OpenSSH key (the `ssh-keygen` default is 16 for
/// keys written here; OpenSSH's own default for new files is 16 as well).
const int sshBcryptDefaultRounds = 16;

/// Largest Argon2 memory cost accepted in a PuTTY PPK v3 file, in KiB (1 GiB). Used by stage 1E.
const int sshArgon2MaxMemoryKiB = 1024 * 1024;

/// Largest Argon2 pass count accepted in a PuTTY PPK v3 file. Used by stage 1E.
const int sshArgon2MaxPasses = 32;

/// Largest Argon2 parallelism (lanes) accepted in a PuTTY PPK v3 file. Used by stage 1E.
const int sshArgon2MaxParallelism = 16;

/// Largest PBKDF2 iteration count accepted in a PKCS#8 `ENCRYPTED PRIVATE KEY` file. Used by stage 1E.
const int sshPbkdf2MaxIterations = 1000000;

/// Whether [rounds] is a bcrypt round count this code will run: at least 1 and at most [sshBcryptMaxRounds].
bool isAcceptableBcryptRounds(int rounds) => rounds >= 1 && rounds <= sshBcryptMaxRounds;
