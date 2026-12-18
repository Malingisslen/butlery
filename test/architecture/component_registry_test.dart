import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The design lab's COMPONENT_MAP is generated from this registry, so a widget
// that is renamed or moved must be fixed here or the lab points at nothing.
void main() {
  final registry =
      jsonDecode(File('design/component-registry.json').readAsStringSync())
          as Map<String, dynamic>;
  final components = (registry['components'] as List)
      .cast<Map<String, dynamic>>();

  final allWidgetSource = Directory('lib/widgets')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .map((f) => f.readAsStringSync())
      .join('\n');

  bool declares(String source, String widget) =>
      RegExp('class $widget\\b').hasMatch(source);

  test('kitClass values are unique', () {
    final classes = components.map((c) => c['kitClass']).toList();
    expect(classes.toSet().length, classes.length);
  });

  for (final c in components) {
    final kitClass = c['kitClass'] as String;
    final path = c['path'] as String;
    final widgets = (c['widget'] as String).split(' / ');

    test('$kitClass path exists and declares its widget', () {
      final isDir = Directory(path).existsSync();
      expect(isDir || File(path).existsSync(), isTrue, reason: path);
      final source = isDir
          ? Directory(path)
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('.dart'))
                .map((f) => f.readAsStringSync())
                .join('\n')
          : File(path).readAsStringSync();
      // The first widget is the one the path names; the others in a
      // "A / B" entry are siblings that may live in a neighbouring file.
      expect(declares(source, widgets.first), isTrue, reason: widgets.first);
      for (final w in widgets.skip(1)) {
        expect(declares(allWidgetSource, w), isTrue, reason: w);
      }
    });
  }
}
