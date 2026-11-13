/// Compares two byte sequences without returning early on the first difference.
///
/// Only the lengths are compared with an early return. Every length in the protocol is public (a SHA-1 is always 20
/// bytes, an IV 16), so that leaks nothing about the secret. Use this for every MAC, digest or proof comparison; never
/// use `==` on the strings.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}
