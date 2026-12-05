// A link tapped in another app starts its target inside that app's task, so a
// link filter on MainActivity opened a second Butlery inside Messenger. Links
// must land on LinkReceiverActivity, which hands them to MainActivity.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _activityBlock(String manifest, String name) {
  final start = manifest.indexOf('android:name="$name"');
  expect(start, isNot(-1), reason: '$name saknas i manifestet');
  final end = manifest.indexOf('</activity>', start);
  return manifest.substring(start, end);
}

void main() {
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();

  test('MainActivity takes no links', () {
    final main = _activityBlock(manifest, '.MainActivity');
    expect(main, isNot(contains('android.intent.action.VIEW')));
  });

  test('LinkReceiverActivity takes every link the app opens', () {
    final receiver = _activityBlock(manifest, '.LinkReceiverActivity');
    expect(receiver, contains('android.intent.action.VIEW'));
    expect(receiver, contains('android:host="app.butlery.se"'));
    expect(receiver, contains('android:scheme="butlery"'));
    expect(receiver, contains(r'android:host="${authLinkHost}"'));
    expect(receiver, contains('android:excludeFromRecents="true"'));
    expect(receiver, contains('android:noHistory="true"'));
  });

  test(
    'LinkReceiverActivity hands the link to MainActivity in its own task',
    () {
      final source = File(
        'android/app/src/main/kotlin/se/butlery/app/LinkReceiverActivity.kt',
      ).readAsStringSync();
      expect(source, contains('Intent(this, MainActivity::class.java)'));
      expect(source, contains('.setData(link)'));
      expect(source, contains('Intent.FLAG_ACTIVITY_NEW_TASK'));
    },
  );
}
