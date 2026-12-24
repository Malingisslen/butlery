/// The Swedish possessive of a name: an s is added unless the name already
/// ends in s, x or z, and never an apostrophe.
String swedishGenitive(String name) =>
    RegExp(r'[sxz]$', caseSensitive: false).hasMatch(name.trimRight())
    ? name
    : '${name}s';
