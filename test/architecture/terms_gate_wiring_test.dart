// terms_gate_test.dart proves what TermsGate does; this proves ButleryApp uses
// it. Mounting ButleryApp needs the app bootstrap, so its source is read, as in
// app_root_insets_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File('lib/app/butlery_app.dart')
      .readAsLinesSync()
      .where((line) => !line.trimLeft().startsWith('//'))
      .join(' ')
      .replaceAll(RegExp(r'\s+'), ' ');

  test('ButleryApp lays the terms gate over every page', () {
    final gate = RegExp(
      r'child: TermsGate\( key: _termsGate, .*?'
      r'<ConsentService>\(\)\.needsTermsAcceptance\(\), .*?'
      r'acceptCurrentTerms\( .*?'
      r'appNavigator: appNavigatorKey, insets: appRootInsets, '
      r'child: AppKeyboardLayer\( .*?'
      r'FeedbackAwareScaffoldMessenger\(',
    );
    final builder = source.indexOf('builder: (context, child)');
    expect(builder, isNot(-1), reason: 'the MaterialApp builder is gone');
    expect(gate.hasMatch(source.substring(builder)), isTrue);
  });

  test("Android's back asks the gate first", () {
    expect(
      source,
      contains(
        'Future<bool> didPopRoute() async => '
        'await _termsGate.currentState?.handleBack() ?? false;',
      ),
    );
  });
}
