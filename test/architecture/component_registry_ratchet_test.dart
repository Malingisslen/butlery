// A shared widget in lib/widgets/common is either named in
// design/component-registry.json (the design lab's map from kit class to
// widget) or listed in component_registry_unregistered.txt. The list is the
// residue from before this check: a new public widget may not join it, and a
// widget that gets registered, renamed or removed leaves it in the same change.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _widgetClass = RegExp(
  r'^class ([A-Z]\w*) extends (?:StatelessWidget|StatefulWidget)\b',
  multiLine: true,
);

Set<String> _registered() {
  final json =
      jsonDecode(File('design/component-registry.json').readAsStringSync())
          as Map<String, dynamic>;
  return {
    for (final c in json['components'] as List)
      for (final n in (c as Map<String, dynamic>)['widget'].toString().split(
        ' / ',
      ))
        n.trim(),
  };
}

Set<String> _declared() {
  final out = <String>{};
  for (final e in Directory('lib/widgets/common').listSync(recursive: true)) {
    if (e is! File || !e.path.endsWith('.dart')) continue;
    for (final m in _widgetClass.allMatches(e.readAsStringSync())) {
      out.add(m.group(1)!);
    }
  }
  return out;
}

void main() {
  final declared = _declared();
  final registered = _registered();
  final residue = File(
    'test/architecture/component_registry_unregistered.txt',
  ).readAsLinesSync().where((l) => l.trim().isNotEmpty).toSet();

  test('a new shared widget is registered, not added to the residue', () {
    final fresh = declared.difference(registered).difference(residue).toList()
      ..sort();
    expect(
      fresh,
      isEmpty,
      reason:
          'Register these in design/component-registry.json (kitClass, '
          'widget, path), then run dart run tools/mockup_kit.dart.',
    );
  });

  test('the residue only shrinks: every row is still declared and '
      'unregistered', () {
    final stale = residue.where(
      (n) => !declared.contains(n) || registered.contains(n),
    );
    expect(
      stale.toList()..sort(),
      isEmpty,
      reason: 'Remove these rows from component_registry_unregistered.txt.',
    );
  });
}
