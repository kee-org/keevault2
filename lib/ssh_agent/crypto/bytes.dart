/// Whether [a] and [b] hold the same bytes. Compares every byte once the lengths match. Used for public values and for
/// blob comparisons; no secret-derived MAC is compared with it.
bool bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var same = true;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) same = false;
  }
  return same;
}
