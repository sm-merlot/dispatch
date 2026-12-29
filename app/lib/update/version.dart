/// Whether version [a] is newer than [b]. Not when either can't be read.
bool isNewer(String a, String b) {
  final (x, y) = (versionParts(a), versionParts(b));
  if (x == null || y == null) return false;
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

List<int>? versionParts(String version) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(version);
  return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
}
