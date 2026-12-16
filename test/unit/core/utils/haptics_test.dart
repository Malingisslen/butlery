import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/utils/haptics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String?>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String?);
          }
          return null;
        });
  });

  tearDown(() {
    AppHaptics.webOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('each strength sends its own platform haptic', () async {
    await AppHaptics.light();
    await AppHaptics.medium();
    await AppHaptics.selection();
    expect(calls, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.selectionClick',
    ]);
  });

  test('on web nothing is sent', () async {
    AppHaptics.webOverride = true;
    await AppHaptics.light();
    await AppHaptics.medium();
    await AppHaptics.selection();
    expect(calls, isEmpty);
  });
}
