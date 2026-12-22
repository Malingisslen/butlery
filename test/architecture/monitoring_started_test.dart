import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// BUT-2585: `ConnectivityMonitoringService.startMonitoring()` had no caller, so
/// the service kept its "online" defaults for the whole life of the app.
/// A public `start…Monitoring` or `initialize…Monitoring` method exists to be
/// called by someone else, so one nobody calls is a dead switch.
void main() {
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
  final sources = {
    for (final f in libFiles)
      f.path.replaceAll('\\', '/'): f.readAsStringSync(),
  };

  final definition = RegExp(
    r'^\s*(?:void|Future<void>)\s+((?:start|initialize)\w*Monitoring)\(',
    multiLine: true,
  );

  test(
    'every public start…/initialize…Monitoring method has a caller outside its file',
    () {
      final dead = <String>[];
      sources.forEach((path, text) {
        for (final m in definition.allMatches(text)) {
          final name = m.group(1)!;
          final call = RegExp('\\.$name\\(');
          final called = sources.entries.any(
            (e) => e.key != path && call.hasMatch(e.value),
          );
          if (!called) dead.add('$path: $name');
        }
      });
      expect(dead, isEmpty, reason: 'Never started: $dead');
    },
  );

  test('the app starts connectivity monitoring at module initialize', () {
    final social = sources['lib/core/di/modules/social_module.dart']!;
    expect(
      RegExp(
        r'<ConnectivityMonitoringService>\(\)\s*\.startMonitoring\(',
      ).hasMatch(social),
      isTrue,
    );
  });
}
