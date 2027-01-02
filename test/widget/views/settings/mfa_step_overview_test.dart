// Mer del 5c, 68 B: with two-step verification off, Tvåstegsverifiering lists
// the four steps before the button that starts it. Layout and copy only; the
// enrollment itself is pinned in mfa_settings_view_test.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/auth/mfa_types.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/views/settings/mfa_settings_view.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockAuthMfaService extends Mock implements AuthMfaService {}

class _MockAuthService extends Mock implements AuthService {}

class _FakeFactor extends Fake implements MfaFactorInfo {
  @override
  String? get displayName => 'Autentiseringsapp';

  @override
  double? get enrollmentTimestamp => 1759320000;
}

void main() {
  final sv = AppLocalizationsSv();
  late _MockAuthMfaService mfa;

  final steps = [
    sv.mfaStepDownloadApp,
    sv.mfaStepSaveBackupCodes,
    sv.mfaStepAddKey,
    sv.mfaStepEnterCode,
  ];

  setUp(() async {
    await GetIt.instance.reset();
    mfa = _MockAuthMfaService();
    GetIt.instance.registerSingleton<AuthMfaService>(mfa);
    final auth = _MockAuthService();
    when(() => auth.isAuthenticated).thenReturn(true);
    GetIt.instance.registerSingleton<AuthService>(auth);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pump(WidgetTester tester, {required bool on}) async {
    when(() => mfa.hasMfaEnabled()).thenAnswer((_) async => on);
    when(
      () => mfa.getEnrolledFactors(),
    ).thenAnswer((_) async => on ? [_FakeFactor()] : []);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const MfaSettingsView(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('off: the four steps are listed in order above the button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pump(tester, on: false);

    final turnOn = tester.getTopLeft(find.byKey(const ValueKey('mfa.turnOn')));
    var above = tester.getTopLeft(find.text(sv.mfaAppIntro)).dy;
    for (final (i, step) in steps.indexed) {
      expect(find.text(step), findsOneWidget, reason: step);
      expect(find.text('${i + 1}.'), findsOneWidget, reason: step);
      final y = tester.getTopLeft(find.text(step)).dy;
      expect(y, greaterThan(above), reason: '$step is below the line before');
      above = y;
    }
    expect(above, lessThan(turnOn.dy));
  });

  testWidgets('off: a screen reader hears each step with its number', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, on: false);

    for (final (i, step) in steps.indexed) {
      expect(find.bySemanticsLabel('${i + 1}. $step'), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('on: no step overview, only the registered method', (
    tester,
  ) async {
    await pump(tester, on: true);

    for (final step in steps) {
      expect(find.text(step), findsNothing);
    }
    expect(find.text(sv.mfaOnTitle), findsOneWidget);
    expect(find.text(sv.mfaRemoveLink), findsOneWidget);
    expect(find.byKey(const ValueKey('mfa.turnOn')), findsNothing);
  });

  testWidgets('off: fits at 320 dp and 200 % text', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pump(tester, on: false);

    expect(tester.takeException(), isNull);
    for (final step in steps) {
      await tester.ensureVisible(find.text(step));
      await tester.pumpAndSettle();
      expect(find.text(step), findsOneWidget);
    }
    await tester.ensureVisible(find.byKey(const ValueKey('mfa.turnOn')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
