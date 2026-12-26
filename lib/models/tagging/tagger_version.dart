/// What a stored `generatorVersion` says: which tagger made the result, and
/// whether something has marked it since. Written as `2.4.24`, as
/// `marker@2.4.24`, as `2.4.24-suffix`, or as a bare marker (`failed`).
class TaggerStamp {
  const TaggerStamp._(this.marker, this.version, this.suffix);

  factory TaggerStamp.parse(String? value) {
    if (value == null || value.isEmpty) {
      return const TaggerStamp._(null, null, null);
    }
    final at = value.lastIndexOf('@');
    final marker = at < 0 ? null : value.substring(0, at);
    final match = _version.firstMatch(value.substring(at + 1));
    if (match == null) return TaggerStamp._(marker ?? value, null, null);
    return TaggerStamp._(marker, match.group(1), match.group(2));
  }

  static final RegExp _version = RegExp(r'^(\d+(?:\.\d+)*)(?:-(.+))?$');

  /// Why the result is not a finished answer, such as `failed`.
  final String? marker;

  /// The tagger that made it; null when the value does not say.
  final String? version;

  final String? suffix;

  /// A finished result nobody has marked.
  bool get isPlain => version != null && marker == null && suffix == null;

  bool isNewerThan(String current) =>
      version != null && compareTaggerVersions(version!, current) > 0;
}

/// Part by part as numbers, so 2.4.10 is newer than 2.4.9.
int compareTaggerVersions(String a, String b) {
  final left = a.split('.').map(int.parse).toList();
  final right = b.split('.').map(int.parse).toList();
  for (var i = 0; i < left.length || i < right.length; i++) {
    final diff =
        (i < left.length ? left[i] : 0) - (i < right.length ? right[i] : 0);
    if (diff != 0) return diff;
  }
  return 0;
}
