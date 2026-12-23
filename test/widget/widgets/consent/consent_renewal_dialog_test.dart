/// Widget test for the BUT-465 re-consent renewal dialog.
///
/// Scope:
///   1. Renders the Swedish l10n title + both action buttons.
///   2. "Senare" dismisses the dialog without navigating.
///   3. Both buttons that open Samtycken open it with the terms unfolded.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/user_service.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/viewmodels/account/consent_viewmodel.dart';
import 'package:butlery/views/account/consent_management_view.dart';
import 'package:butlery/widgets/consent/consent_renewal_dialog.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  group('opening Samtycken from the dialog', () {
    late MockConsentService service;

    setUp(() async {
      await GetIt.instance.reset();
      ServiceLocator.reset();
      ServiceLocator.initialize(DIContainer());
      service = MockConsentService();
      when(() => service.readConsent(refresh: true)).thenAnswer(
        (_) async => UserConsent(
          userId: 'anna',
          purposes: const ConsentPurposes(
            essentialServices: true,
            dataProcessing: true,
          ),
          grantedAt: DateTime(2026, 6, 12),
          consentVersion: '1.0.0',
          deviceInfo: 'test',
        ),
      );
      when(service.needsConsentRenewal).thenAnswer((_) async => true);
      GetIt.instance.registerSingleton<ConsentService>(service);
      // Samtycken also shows the user's own allergy row.
      GetIt.instance.registerSingleton<UserService>(MockUserService());
    });

    tearDown(() async {
      ServiceLocator.reset();
      await GetIt.instance.reset();
    });

    Future<void> open(WidgetTester tester, {ConsentViewModel? vm}) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () =>
                  ConsentRenewalDialog.show(context, viewModel: vm),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    bool termsOpen(WidgetTester tester) => tester
        .widget<ConsentManagementView>(find.byType(ConsentManagementView))
        .startWithTermsOpen;

    testWidgets('"Granska samtycken" opens it with the terms unfolded', (
      tester,
    ) async {
      await open(tester);

      await tester.tap(find.text('Granska samtycken'));
      await tester.pumpAndSettle();

      expect(termsOpen(tester), isTrue);
    });

    testWidgets('"Låt mig välja själv" opens it with the terms unfolded', (
      tester,
    ) async {
      final vm = ConsentViewModel(consentService: service);
      addTearDown(vm.dispose);
      await vm.loadConsent();
      await open(tester, vm: vm);

      await tester.tap(find.text('Låt mig välja själv'));
      await tester.pumpAndSettle();

      expect(termsOpen(tester), isTrue);
    });
  });

  group('BUT-465 ConsentRenewalDialog', () {
    testWidgets('renders Swedish title + both action buttons', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => ConsentRenewalDialog.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text('Vi har uppdaterat våra användarvillkor'),
        findsOneWidget,
      );
      expect(find.text('Granska samtycken'), findsOneWidget);
      expect(find.text('Senare'), findsOneWidget);
    });

    testWidgets('"Senare" dismisses the dialog without navigation', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => ConsentRenewalDialog.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Senare'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });
  });
}
