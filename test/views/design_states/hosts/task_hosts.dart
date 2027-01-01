/// P8-U01 hosts: import, cooking mode and profile/settings.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/notification_preferences.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/notifications/notification_permission_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/views/more/account_area_view.dart';
import 'package:butlery/views/photo_import/heirloom_section.dart';
import 'package:butlery/views/settings/notification_preferences_view.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../state_harness.dart';
import '../state_host.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _MockPhotoImportViewModel extends Mock implements PhotoImportViewModel {}

class _MockPersistence extends Mock implements PersistenceService {}

class _MockAuthMfa extends Mock implements AuthMfaService {}

class _FakeTts extends Fake implements TtsService {
  @override
  bool get isAvailable => false;

  @override
  bool get isSpeaking => false;

  @override
  Future<void> init() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _FakeCapture extends Fake implements VoiceCaptureService {
  @override
  bool get isRecording => false;

  @override
  Future<void> cancelRecording() async {}
}

class _FakeSubstitutions extends Fake implements SubstitutionSuggestionService {
  @override
  Future<List<IngredientSubstitution>> suggestFor(
    String ingredientName,
  ) async => const [];
}

/// No rotation, no wake lock, no system UI change under test.
class _NoEffects implements CookingSessionEffects {
  const _NoEffects();

  @override
  void lockLandscape() {}

  @override
  void lockPortrait() {}

  @override
  void releaseOrientation() {}

  @override
  void keepScreenAwake({required bool on}) {}

  @override
  void edgeToEdge() {}
}

/// The clipboard answers empty, so the import view proposes nothing.
void _emptyClipboard(HostContext ctx) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.getData') {
      return <String, dynamic>{'text': ''};
    }
    return null;
  });
  ctx.disposers.add(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

Widget _smartImport(HostContext ctx, {Future<ImportManagerResult>? pending}) {
  _emptyClipboard(ctx);
  final manager = _MockImportManager();
  if (pending != null) {
    when(
      () => manager.autoImport(
        any(),
        preferredStrategy: any(named: 'preferredStrategy'),
        options: any(named: 'options'),
        onProgress: any(named: 'onProgress'),
      ),
    ).thenAnswer((_) => pending);
  }
  TestServiceLocator.registerMock<ImportManager>(manager);
  return const SmartImportView();
}

Widget _heirloomOffline() {
  final vm = _MockPhotoImportViewModel();
  when(() => vm.isHeirloom).thenReturn(true);
  when(() => vm.isOfflineQueued).thenReturn(true);
  when(() => vm.heirloomWriterName).thenReturn('Mormor Ingrid');
  when(() => vm.heirloomYear).thenReturn(1962);
  when(() => vm.heirloomNote).thenReturn('Skrivet på baksidan av en kalender');
  // As photo_import_view.dart places it: in the photo import page
  // ("Importera från foto") and its scrolling column, under the chosen photo,
  // below the page's offline banner.
  return Scaffold(
    appBar: ButleryTopBar.undersida(title: sv.importFromPhoto),
    body: Column(
      children: [
        LayoutComponents.offlineIndicator(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: HeirloomSection(viewModel: vm),
          ),
        ),
      ],
    ),
  );
}

Widget _cooking({
  GuestNeeds? guestNeeds,
  UserAllergenPreferences? householdAllergens,
}) {
  final persistence = _MockPersistence();
  when(() => persistence.getInt(any())).thenAnswer((_) async => null);
  when(() => persistence.setInt(any(), any())).thenAnswer((_) async {});
  when(() => persistence.getBool(any())).thenAnswer((_) async => true);
  when(() => persistence.setBool(any(), any())).thenAnswer((_) async {});
  TestServiceLocator.registerMock<PersistenceService>(persistence);
  TestServiceLocator.registerMock<TtsService>(_FakeTts());
  TestServiceLocator.registerMock<VoiceCaptureService>(_FakeCapture());
  TestServiceLocator.registerMock<StepTimerService>(StepTimerService());
  TestServiceLocator.registerMock<SubstitutionSuggestionService>(
    _FakeSubstitutions(),
  );
  final view = CookingModeView(
    recipe: RecipeFactory.build(
      id: 'r1',
      title: 'Krämig svamppasta med timjan',
      ingredients: [
        '400 g färska champinjoner',
        '3 dl grädde',
        '400 g pasta',
        '2 st vitlöksklyftor',
        '50 g parmesan, riven',
      ],
      instructions: [
        'Skiva svampen och stek den gyllene i smör.',
        'Tillsätt grädden och låt sjuda 15 min under omrörning.',
        'Koka pastan enligt anvisning, spara lite pastavatten.',
        'Rör ner timjan och vänd ner pastan.',
        'Smaka av med salt och peppar.',
        'Servera med riven parmesan.',
      ],
      portions: 4,
    ),
    effects: const _NoEffects(),
    guestNeeds: guestNeeds,
    householdAllergens: householdAllergens,
  );
  // A dish for guests has cream in it, and nobody has checked it for nuts.
  if (guestNeeds != null || householdAllergens != null) {
    view.recipe.core.tagResult = TagResult(
      tags: const {},
      allergenStatus: const {'laktos': TriState.contains},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime(2026, 9, 1),
      generatorVersion: kTagGeneratorVersion,
    );
  }
  return view;
}

/// Cooking mode where the household tracks [householdAllergens].
StateHost cookingHost({required UserAllergenPreferences householdAllergens}) =>
    StateHost(
      landscape: true,
      build: (ctx) async => _cooking(householdAllergens: householdAllergens),
    );

/// Cooking mode for a party whose guests avoid nuts and lactose (V-257).
final guestCookingHost = StateHost(
  landscape: true,
  build: (ctx) async =>
      _cooking(guestNeeds: const GuestNeeds({'nötter', 'laktos'})),
);

MockAuthService _securityAuth({Future<bool> Function()? reauth}) {
  final auth = MockAuthService()..setAuthState(isAuthenticated: true);
  when(
    () => auth.reauthenticateWithPassword(any()),
  ).thenAnswer((_) => reauth?.call() ?? Future.value(true));
  // A password account with nothing linked, as Konto & säkerhet reads it.
  for (final provider in SignInProvider.values) {
    when(() => auth.isProviderLinked(provider)).thenReturn(false);
  }
  TestServiceLocator.registerMock<AuthService>(auth);
  final mfa = _MockAuthMfa();
  when(mfa.getEnrolledFactors).thenAnswer((_) async => []);
  when(mfa.hasMfaEnabled).thenAnswer((_) async => false);
  TestServiceLocator.registerMock<AuthMfaService>(mfa);
  return auth;
}

final taskHosts = <String, StateHost>{
  'import-av-recept::DEFAULT': StateHost(
    build: (ctx) async => _smartImport(ctx),
  ),
  'import-av-recept::LOADING': StateHost(
    build: (ctx) async =>
        _smartImport(ctx, pending: Completer<ImportManagerResult>().future),
    reach: (tester, ctx) async {
      await tester.enterText(
        find.byType(TextField).first,
        'https://www.koket.se/kramig-svamppasta',
      );
      await tester.pump();
      final button = find.byKey(const ValueKey('test-smart-import-url'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    },
  ),
  'import-av-recept::OFFLINE': StateHost(
    online: false,
    build: (ctx) async => _heirloomOffline(),
  ),
  'matlagningsläge::DEFAULT': StateHost(
    landscape: true,
    build: (ctx) async => _cooking(),
  ),
  'matlagningsläge::OFFLINE': StateHost(
    landscape: true,
    online: false,
    build: (ctx) async => _cooking(),
  ),
  // The password and e-mail forms are sheets over Konto & säkerhet (Mer del
  // 5b), so each state opens its sheet from the account page.
  'profil-inställningar::DEFAULT': StateHost(
    build: (ctx) async {
      _securityAuth();
      return const AccountAreaView();
    },
    reach: (tester, ctx) async {
      await tester.tap(find.text(sv.settingsAccountPassword));
      await tester.pumpAndSettle();
    },
  ),
  'profil-inställningar::LOADING': StateHost(
    build: (ctx) async {
      _securityAuth(reauth: () => Completer<bool>().future);
      return const AccountAreaView();
    },
    reach: (tester, ctx) async {
      await tester.tap(find.text(sv.settingsAccountEmail));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'hemligt-losenord');
      await tester.enterText(fields.at(1), 'malin@example.com');
      await tester.pump();
      final button = find.widgetWithText(
        ElevatedButton,
        sv.accountSecurityChangeEmail,
      );
      await Scrollable.ensureVisible(tester.element(button), alignment: 1);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
    },
  ),
  'profil-inställningar::OFFLINE': StateHost(
    online: false,
    build: (ctx) async {
      final notifications = MockNotificationService();
      when(
        notifications.getPreferences,
      ).thenAnswer((_) async => NotificationPreferences.defaults());
      TestServiceLocator.registerMock<NotificationService>(notifications);
      final permission = MockNotificationPermissionService();
      when(permission.blockedInSystem).thenAnswer((_) async => false);
      TestServiceLocator.registerMock<NotificationPermissionService>(
        permission,
      );
      return const NotificationPreferencesView();
    },
  ),
};
