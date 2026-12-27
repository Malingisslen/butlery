// The fullest usual weeks exactly as the app sends them, pinned in a fixture
// that `functions/src/__tests__/usual-weeks-rules.test.ts` sends to the
// emulator, so a field the Dart model adds is tried against `firestore.rules`
// and against its cap on expressions.
//
// Regenerate after an intended change of shape:
//   UPDATE_USUAL_WEEKS_FIXTURE=1 flutter test test/unit/models/menu/usual_weeks_rules_fixture_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/usual_weeks_serialization.dart';

import 'full_usual_weeks.dart';

const _path = 'test/fixtures/usual_weeks/full.json';

void main() {
  test('the usual weeks the app writes match the rules fixture', () {
    final actual = const JsonEncoder.withIndent(
      '  ',
    ).convert(usualWeeksToFirestore(fullUsualWeeks(), epoch: 1));
    if (Platform.environment['UPDATE_USUAL_WEEKS_FIXTURE'] == '1') {
      File(_path).writeAsStringSync('$actual\n');
    }
    expect(actual, File(_path).readAsStringSync().trim());
  });
}
