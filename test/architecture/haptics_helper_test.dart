// Every haptic goes through AppHaptics, so strength and the web rule live in
// one file.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Direct HapticFeedback calls in [code]; `enableHapticFeedback` is a config
/// flag and does not match.
List<String> rawHapticCalls(String path, String code) => [
  for (final m in RegExp(r'\bHapticFeedback\s*\.\s*\w+').allMatches(code))
    '$path ${m.group(0)}',
];

void main() {
  test('no file under lib/ calls HapticFeedback except haptics.dart', () {
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll('\\', '/');
      if (path == 'lib/core/utils/haptics.dart') continue;
      found.addAll(rawHapticCalls(path, f.readAsStringSync()));
    }
    expect(found, isEmpty, reason: 'use AppHaptics.light/medium/selection');
  });

  test('the scan sees what it is meant to catch', () {
    expect(rawHapticCalls('x', 'HapticFeedback.lightImpact();'), hasLength(1));
    expect(
      rawHapticCalls('x', 'onTap: HapticFeedback.selectionClick,'),
      hasLength(1),
    );
    expect(rawHapticCalls('x', 'enableHapticFeedback: false'), isEmpty);
    expect(rawHapticCalls('x', 'AppHaptics.light();'), isEmpty);
  });
}
