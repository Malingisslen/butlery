/// A lookup of an IP literal answers without a network, so a probe that asks
/// for one reads "online" forever (BUT-2856).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final lookups = RegExp(r'InternetAddress\s*\.\s*lookup');
  final quoted = RegExp('\'([^\'\\n]*)\'|"([^"\\n]*)"');

  Iterable<String> literalsIn(String source) sync* {
    for (final match in quoted.allMatches(source)) {
      final value = match.group(1) ?? match.group(2)!;
      if (InternetAddress.tryParse(value) != null) yield value;
    }
  }

  test('no file that looks names up holds an IP address literal', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => lookups.hasMatch(f.readAsStringSync()))
        .toList();
    expect(files, isNotEmpty, reason: 'the scan must find the probe');

    final found = {
      for (final file in files)
        if (literalsIn(file.readAsStringSync()).isNotEmpty)
          file.path: literalsIn(file.readAsStringSync()).toList(),
    };
    expect(found, isEmpty);
  });

  test('the scan sees IPv4 and IPv6 literals and not host names', () {
    expect(
      literalsIn("a('1.1.1.1'); b(\"2606:4700::1111\"); c('google.com');"),
      ['1.1.1.1', '2606:4700::1111'],
    );
  });
}
