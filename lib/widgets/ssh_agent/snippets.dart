// The text the settings screen offers to copy so that ssh, and programs that read SSH_AUTH_SOCK, use the agent. Pure
// functions (no Flutter), so the quoting is unit tested. Paths are not secret; they are only quoted for their syntax.
library;

/// The host the per-host snippet uses until the user replaces it.
const String sshSnippetPlaceholderHost = 'example.com';

/// A value for `ssh_config`, in double quotes. OpenSSH's config parser reads `\\` and `\"` inside quotes, so those are
/// escaped and nothing else is.
String sshConfigQuoted(String value) => '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// A value for a POSIX shell, in double quotes. Inside double quotes the shell reads `$`, `` ` ``, `"` and `\` specially,
/// so each of those gets a backslash.
String shellQuoted(String value) => '"${value.replaceAllMapped(RegExp(r'[\\"$`]'), (m) => '\\${m[0]}')}"';

/// `Host *` with `IdentityAgent` for every connection. [displayPath] keeps `~` for the home directory, which OpenSSH
/// expands in `IdentityAgent`.
String sshAllHostsSnippet(String displayPath) => 'Host *\n  IdentityAgent ${sshConfigQuoted(displayPath)}';

/// A block for one host, with `IdentitiesOnly yes` so that ssh offers the agent's keys to that host alone.
String sshHostSnippet(String displayPath, {String host = sshSnippetPlaceholderHost}) =>
    'Host $host\n  IdentityAgent ${sshConfigQuoted(displayPath)}\n  IdentitiesOnly yes';

/// The shell line that sets `SSH_AUTH_SOCK`. It needs the real absolute [path], because it is run by a shell that does
/// not expand `~` in a quoted value.
String shellExportSnippet(String path) => 'export SSH_AUTH_SOCK=${shellQuoted(path)}';
