// Samtycken under Integritet & data: the switches change a draft and "Spara
// mina val" writes one consent record, a failed save shows what is really
// stored, and "Återkalla allt valfritt" confirms before it revokes. The
// choices come first; the terms that cannot be switched off fold away below
// them, with the sentence saying so always in sight.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/account/consent_viewmodel.dart';
import 'package:butlery/views/account/consent_management_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

void main() {
  final sv = AppLocalizationsSv();
  late MockConsentService service;
  late ConsentViewModel viewModel;
  late ConsentPurposes stored;

  setUpAll(() {
    registerFallbackValue(
      const ConsentPurposes(essentialServices: true, dataProcessing: true),
    );
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    production.ServiceLocator.initialize(DIContainer());
    TestServiceLocator.registerMock<UserService>(MockUserService());
    stored = const ConsentPurposes(
      essentialServices: true,
      dataProcessing: true,
      analytics: true,
    );
    service = MockConsentService();
    when(() => service.readConsent(refresh: true)).thenAnswer(
      (_) async => UserConsent(
        userId: 'u1',
        purposes: stored,
        grantedAt: DateTime(2026, 1, 1),
        consentVersion: '1.1.0',
        deviceInfo: 'test',
      ),
    );
    when(service.needsConsentRenewal).thenAnswer((_) async => false);
    when(() => service.saveConsent(any())).thenAnswer((inv) async {
      stored = inv.positionalArguments.first as ConsentPurposes;
      return true;
    });
    when(service.revokeOptionalConsents).thenAnswer((_) async {
      stored = const ConsentPurposes(
        essentialServices: true,
        dataProcessing: true,
      );
      return true;
    });
    viewModel = ConsentViewModel(consentService: service);
  });

  tearDown(() async {
    viewModel.dispose();
    production.ServiceLocator.reset();
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> pump(
    WidgetTester tester, {
    String? backTo,
    bool startWithTermsOpen = false,
    Size size = const Size(800, 2400),
    Route<dynamic>? Function(RouteSettings)? onGenerateRoute,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        onGenerateRoute: onGenerateRoute,
        child: ChangeNotifierProvider<ConsentViewModel>.value(
          value: viewModel,
          child: ConsentManagementView(
            backTo: backTo,
            startWithTermsOpen: startWithTermsOpen,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder requiredNote() =>
      find.textContaining(sv.consentRequiredNoteBefore.trim());

  Finder switchOf(String label) => find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
    matching: find.byType(Switch),
  );

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text(sv.consentSaveMyChoices));
    await tester.tap(find.text(sv.consentSaveMyChoices));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the four optional purposes as switches, with Spara mina '
      'val, and the two locked ones once the terms are open', (tester) async {
    await pump(tester, startWithTermsOpen: true);

    expect(find.text(sv.consentEssentialTitle), findsOneWidget);
    expect(find.text(sv.consentDataProcessing), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));
    expect(find.text(sv.consentSocial), findsNothing);
    expect(tester.widget<Switch>(switchOf(sv.consentAnalytics)).value, isTrue);
    expect(
      tester.widget<Switch>(switchOf(sv.consentPushNotifications)).value,
      isFalse,
    );
    expect(find.text(sv.consentSaveMyChoices), findsOneWidget);
    expect(
      find.text(sv.consentSavedVersion('1.1.0', '1 januari', ' · test')),
      findsOneWidget,
    );
    expect(find.byType(StyledCard), findsNothing);
    expect(find.text(sv.settingsBlockedPeople), findsNothing);
    expect(find.text(sv.blockedUsersTitle), findsNothing);
  });

  testWidgets('Back is named after where the caller says it leads, and '
      'names none from the renewal dialog', (tester) async {
    ButleryTopBar bar() => tester.widget(find.byType(ButleryTopBar));
    await pump(tester, backTo: sv.settingsPrivacyAreaTitle);
    expect(bar().backTo, 'Integritet och data');

    await pump(tester);
    expect(bar().backTo, isNull);
  });

  testWidgets('flipping a switch saves nothing until Spara mina val, and '
      'then only that purpose changed', (tester) async {
    await pump(tester);

    await tester.tap(find.text(sv.consentPushNotifications));
    await tester.pumpAndSettle();
    verifyNever(() => service.saveConsent(any()));

    await save(tester);

    final saved =
        verify(() => service.saveConsent(captureAny())).captured.single
            as ConsentPurposes;
    expect(saved.pushNotifications, isTrue);
    expect(saved.socialFeatures, isFalse);
    expect(saved.analytics, isTrue);
    expect(saved.aiProcessing, isFalse);
    expect(find.text(sv.consentSaved), findsOneWidget);
    expect(
      tester.widget<Switch>(switchOf(sv.consentPushNotifications)).value,
      isTrue,
    );
  });

  testWidgets('the row for the own allergies and diets is on the page '
      '(BUT-2569)', (tester) async {
    await pump(tester);

    expect(find.byKey(const ValueKey('consent-own-allergies')), findsOneWidget);
  });

  testWidgets('a failed read shows a retry, not switches that save as off', (
    tester,
  ) async {
    when(
      () => service.readConsent(refresh: true),
    ).thenThrow(Exception('offline'));
    await pump(tester);

    expect(find.text(sv.consentLoadFailed), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.text(sv.consentSaveMyChoices), findsNothing);

    when(() => service.readConsent(refresh: true)).thenAnswer(
      (_) async => UserConsent(
        userId: 'u1',
        purposes: stored,
        grantedAt: DateTime(2026, 1, 1),
        consentVersion: '1.1.0',
        deviceInfo: 'test',
      ),
    );
    await tester.tap(find.text(sv.commonRetry));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(4));
  });

  testWidgets('consents can be taken back when they could not be read', (
    tester,
  ) async {
    when(
      () => service.readConsent(refresh: true),
    ).thenThrow(Exception('offline'));
    await pump(tester);

    await tester.tap(find.text(sv.consentRevokeAllOptional));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text(sv.consentRevokeAll),
      ),
    );
    await tester.pumpAndSettle();

    verify(service.revokeOptionalConsents).called(1);
  });

  testWidgets('leaving with a changed switch asks first, an unchanged page '
      'leaves quietly', (tester) async {
    await pump(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    await tester.tap(find.text(sv.consentPushNotifications));
    await tester.pumpAndSettle();
    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    expect(find.text(sv.unsavedChangesTitle), findsOneWidget);

    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();
    expect(find.text(sv.unsavedChangesTitle), findsNothing);
    expect(find.byType(ConsentManagementView), findsOneWidget);

    await tester.tap(find.text(sv.consentPushNotifications));
    await tester.pumpAndSettle();
    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    expect(find.text(sv.unsavedChangesTitle), findsNothing);
  });

  testWidgets('a failed save shows the error and the stored state', (
    tester,
  ) async {
    when(() => service.saveConsent(any())).thenAnswer((_) async => false);
    await pump(tester);

    await tester.tap(find.text(sv.consentAiProcessing));
    await tester.pumpAndSettle();
    await save(tester);

    expect(find.text(sv.consentSaved), findsNothing);
    expect(find.textContaining(sv.errorGeneric), findsWidgets);
    expect(
      tester.widget<Switch>(switchOf(sv.consentAiProcessing)).value,
      isFalse,
    );
  });

  testWidgets('Vad vi loggar opens a sheet listing the categories', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text(sv.consentWhatWeLog));
    await tester.pumpAndSettle();

    expect(find.text(sv.consentWhatWeLogIntro), findsOneWidget);
    expect(find.text(sv.consentLogCategoryRecipes), findsOneWidget);
  });

  testWidgets('Historik lists the saved versions', (tester) async {
    when(service.getConsentHistory).thenAnswer(
      (_) async => [
        UserConsent(
          userId: 'u1',
          purposes: stored,
          grantedAt: DateTime(2026, 1, 1),
          consentVersion: '1.0.0',
          deviceInfo: 'test',
        ),
      ],
    );
    await pump(tester);

    await tester.tap(find.text(sv.consentHistory));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('1.0.0 · ${sv.consentAnalytics}'),
      findsOneWidget,
    );
  });

  testWidgets('Återkalla allt valfritt asks first, then revokes', (
    tester,
  ) async {
    await pump(tester);

    await tester.ensureVisible(find.text(sv.consentRevokeAllOptional));
    await tester.tap(find.text(sv.consentRevokeAllOptional));
    await tester.pumpAndSettle();
    expect(find.text(sv.consentRevokeAllTitle), findsOneWidget);
    // The household's allergy consents are not part of this record.
    expect(
      find.textContaining(
        'Allergier påverkas inte: dina egna tar du bort under Mina allergier '
        'och kostval, hushållets ändrar du under Mitt hushåll.',
      ),
      findsOneWidget,
    );
    verifyNever(service.revokeOptionalConsents);

    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();
    verifyNever(service.revokeOptionalConsents);

    await tester.ensureVisible(find.text(sv.consentRevokeAllOptional));
    await tester.tap(find.text(sv.consentRevokeAllOptional));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text(sv.consentRevokeAll),
      ),
    );
    await tester.pumpAndSettle();

    verify(service.revokeOptionalConsents).called(1);
    expect(find.text('Valen på den här sidan har återkallats'), findsOneWidget);
    expect(tester.widget<Switch>(switchOf(sv.consentAnalytics)).value, isFalse);
  });

  testWidgets('Allergier i hushållet sits under Dina val and opens Mitt '
      'hushåll', (tester) async {
    RouteSettings? opened;
    await pump(
      tester,
      onGenerateRoute: (settings) {
        opened = settings;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const SizedBox(),
        );
      },
    );

    final row = find.byKey(const ValueKey('consent-household-allergies'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text(sv.consentHouseholdAllergiesTitle),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row,
        matching: find.text(sv.consentHouseholdAllergiesSubtitle),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(row).dy,
      greaterThan(tester.getTopLeft(find.text(sv.consentAiProcessing)).dy),
    );
    expect(
      tester.getTopLeft(row).dy,
      lessThan(tester.getTopLeft(find.text(sv.consentHistory)).dy),
    );

    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(opened?.name, Routes.settingsFamily);
    expect(opened?.arguments, sv.settingsConsents);
  });

  group('Villkor för att appen finns', () {
    testWidgets('comes after Dina val, the saved line and the two sheets', (
      tester,
    ) async {
      await pump(tester);

      final terms = tester.getTopLeft(find.text(sv.consentTermsHeading)).dy;
      for (final above in [
        find.text(sv.consentYourChoices.toUpperCase()),
        find.text(sv.consentAnalytics),
        find.text(sv.consentAiProcessing),
        find.text(sv.consentSavedVersion('1.1.0', '1 januari', ' · test')),
        find.text(sv.consentHistory),
        find.text(sv.consentWhatWeLog),
      ]) {
        expect(above, findsOneWidget);
        expect(tester.getTopLeft(above).dy, lessThan(terms));
      }
    });

    testWidgets('is folded by default, and the heading, its summary and the '
        'note that these cannot be switched off and the way out is deleting '
        'the account all stay in sight', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      expect(find.text(sv.consentTermsHeading), findsOneWidget);
      expect(find.text(sv.consentTermsSummary), findsOneWidget);
      expect(find.byIcon(ButleryIcons.chevronDown), findsOneWidget);
      expect(requiredNote(), findsOneWidget);
      final note = tester.widget<Text>(requiredNote());
      expect(
        note.textSpan!.toPlainText(),
        sv.consentRequiredNoteBefore +
            sv.consentRequiredNoteBold +
            sv.consentRequiredNoteAfter,
      );
      // Positive control for the fold: these show once it is opened.
      expect(find.text(sv.consentEssentialTitle), findsNothing);
      expect(find.text(sv.consentDataProcessingBody), findsNothing);

      final row = tester
          .getSemantics(find.text(sv.consentTermsHeading))
          .getSemanticsData();
      expect(row.flagsCollection.isButton, isTrue);
      expect(row.flagsCollection.isExpanded, ui.Tristate.isFalse);
      handle.dispose();
    });

    testWidgets('opens unfolded when asked to, as the renewal dialog does', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, startWithTermsOpen: true);

      expect(find.text(sv.consentEssentialTitle), findsOneWidget);
      expect(find.text(sv.consentEssentialBody), findsOneWidget);
      expect(find.text(sv.consentDataProcessingBody), findsOneWidget);
      expect(requiredNote(), findsOneWidget);
      final row = tester
          .getSemantics(find.text(sv.consentTermsHeading))
          .getSemanticsData();
      expect(row.flagsCollection.isExpanded, ui.Tristate.isTrue);
      handle.dispose();
    });

    testWidgets('a tap opens and folds it, keeps the note, and saves '
        'nothing', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      await tester.ensureVisible(find.text(sv.consentTermsHeading));
      await tester.tap(find.text(sv.consentTermsHeading));
      await tester.pumpAndSettle();
      expect(find.text(sv.consentEssentialTitle), findsOneWidget);
      expect(requiredNote(), findsOneWidget);
      expect(
        tester
            .getSemantics(find.text(sv.consentTermsHeading))
            .getSemanticsData()
            .flagsCollection
            .isExpanded,
        ui.Tristate.isTrue,
      );

      await tester.tap(find.text(sv.consentTermsHeading));
      await tester.pumpAndSettle();
      expect(find.text(sv.consentEssentialTitle), findsNothing);
      expect(requiredNote(), findsOneWidget);

      verifyNever(() => service.saveConsent(any()));
      expect(viewModel.hasUnsavedChanges, isFalse);
      handle.dispose();
    });

    for (final open in [false, true]) {
      testWidgets('lays out at 200 % text on a narrow phone, '
          '${open ? 'open' : 'folded'}', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(
          tester,
          startWithTermsOpen: open,
          size: const Size(320, 6000),
        );

        expect(tester.takeException(), isNull);
        expect(find.text(sv.consentTermsHeading), findsOneWidget);
        expect(find.text(sv.consentTermsSummary), findsOneWidget);
        expect(requiredNote(), findsOneWidget);
      });
    }
  });
}
