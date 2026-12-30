import 'dart:io';

String package4Source(String path) => File(path)
    .readAsStringSync()
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'//.*'), '');

List<String> package4Offenders(List<String> files, RegExp pattern) => [
  for (final path in files)
    if (pattern.hasMatch(package4Source(path))) path,
];
