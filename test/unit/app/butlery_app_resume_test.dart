/// BUT-2657. `ButleryApp` needs the app bootstrap to mount, so the resume
/// branch is read from the source, as in app_root_insets_test.dart. What
/// `settlePushToken` does is covered by local_reminder_bootstrap_test.dart.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coming back to the app settles the push token', () {
    final source = File('lib/app/butlery_app.dart')
        .readAsLinesSync()
        .where((line) => !line.trimLeft().startsWith('//'))
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    final start = source.indexOf('state == AppLifecycleState.resumed');
    expect(start, isNot(-1), reason: 'the resume branch is gone');
    final resumed = source.substring(
      start,
      source.indexOf('state == AppLifecycleState.paused', start),
    );

    expect(resumed, contains('_reminderBootstrap?.settlePushToken();'));
  });
}
