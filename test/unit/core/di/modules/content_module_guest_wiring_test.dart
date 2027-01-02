/// BUT-920: the user scope hands the AI service the guest's import session
/// and the signed-in user's guest status, so a guest's recipe import carries
/// the import id the server counts. Resolved through the real module and the
/// real FirebaseFunctions front, with only the platform underneath replaced.
library;

// The platform seams are not exported by cloud_functions and
// firebase_remote_config.
// ignore_for_file: depend_on_referenced_packages

import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_remote_config_platform_interface/firebase_remote_config_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/modules/import_registrations.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

import '../../../../widget/guest/guest_test_support.dart';

class _MockIngredientRepository extends Mock implements IngredientRepository {}

class _Recipes extends Mock implements UnifiedRecipeService {}

class _Personal extends Mock implements PersonalRecipeOperations {}

class _Limiter extends Fake implements ImportRateLimiter {
  @override
  Future<bool> isLlmAvailable() async => true;

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async =>
      const RateLimitAllowed(
        remainingInWindow: 999,
        limitType: LimitType.perMinute,
      );

  @override
  Future<void> recordUsage(ImportOperation operation) async {}
}

class _Consent extends Fake implements ConsentService {
  bool ai = true;

  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => ai;
}

class _Callable extends HttpsCallablePlatform {
  _Callable(
    super.functions,
    super.origin,
    super.name,
    super.options,
    super.uri,
  );

  @override
  Future<dynamic> call([dynamic parameters]) async {
    (functions as _FunctionsPlatform).sent.add(parameters);
    return <String, dynamic>{'success': true, 'estimatedCost': 0.001};
  }
}

class _FunctionsPlatform extends FirebaseFunctionsPlatform
    with MockPlatformInterfaceMixin {
  _FunctionsPlatform() : super(null, 'europe-west1');

  final sent = <dynamic>[];

  @override
  FirebaseFunctionsPlatform delegateFor({
    FirebaseApp? app,
    required String region,
  }) => this;

  @override
  HttpsCallablePlatform httpsCallable(
    String? origin,
    String name,
    HttpsCallableOptions options,
  ) => _Callable(this, origin, name, options, null);
}

/// Both AI switches on, as `FeatureFlagService` sets them at startup.
class _RemoteConfigPlatform extends FirebaseRemoteConfigPlatform {
  @override
  FirebaseRemoteConfigPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseRemoteConfigPlatform setInitialValues({
    required Map<dynamic, dynamic> remoteConfigValues,
  }) => this;

  @override
  bool getBool(String key) => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final platform = _FunctionsPlatform();
  late GetIt userScope;
  late _Consent consent;

  setUpAll(() async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    FirebaseFunctionsPlatform.instance = platform;
    FirebaseRemoteConfigPlatform.instance = _RemoteConfigPlatform();
  });

  Future<void> signInAs({required bool anonymous}) async {
    SharedPreferences.setMockInitialValues({});
    platform.sent.clear();
    final repo = _MockIngredientRepository();
    when(() => repo.getByGroup(any())).thenAnswer((_) async => []);
    GetIt.instance
      ..registerSingleton<IngredientRegistryService>(
        IngredientRegistryService(ingredientRepository: repo),
      )
      ..registerSingleton<ImportRateLimiter>(_Limiter());
    userScope = GetIt.asNewInstance()
      ..registerSingleton<AuthService>(
        FakeAuthService(FakeUser(isAnonymous: anonymous)),
      )
      ..registerSingleton<ConsentService>(consent = _Consent());
    await ContentModule().configureUserScope(userScope);
    await pumpEventQueue();
  }

  tearDown(() async {
    await userScope.reset();
    await GetIt.instance.reset();
  });

  test('a guest\'s structureRecipe carries the id of the session the user '
      'scope registers', () async {
    await signInAs(anonymous: true);
    final session = userScope<GuestImportSession>();
    session.begin();

    await userScope<LlmService>().structureRecipe(text: 'Pannkakor');

    final sent = platform.sent.single as Map;
    expect(sent['guestImportId'], session.currentId);
    expect(sent['guestImportId'], hasLength(20));
  });

  test('a signed-in user\'s structureRecipe carries no import id', () async {
    await signInAs(anonymous: false);

    await userScope<LlmService>().structureRecipe(text: 'Pannkakor');

    expect(platform.sent.single as Map, isNot(contains('guestImportId')));
  });

  group('a link to a page without a recipe, without AI consent (BUT-2841)', () {
    Future<ImportManagerResult> read() async {
      final recipes = _Recipes();
      when(() => recipes.personal).thenReturn(_Personal());
      await userScope.unregister<UnifiedRecipeService>();
      userScope.registerSingleton<UnifiedRecipeService>(recipes);
      consent.ai = false;
      return userScope<ImportManager>().autoImport(
        'https://resor.example/meer',
        options: {
          ImportStrategy.pageHtmlOption:
              '<html><head><title>Resor</title></head><body>'
              '<p>${'Vi skriver om vägen och vädret. ' * 10}</p></body></html>',
          UrlImportStrategy.plainHttpOnlyOption: true,
        },
      );
    }

    /// The import log is sent too, and holds no text.
    Iterable<Map> sentText() =>
        platform.sent.whereType<Map>().where((m) => m.containsKey('text'));

    test('asks a guest with imports left, and offers the button', () async {
      await signInAs(anonymous: true);
      final result = await read();

      expect(result.aiNotRead, AiNotRead.consentMissing);
      expect(result.aiCouldRead, isTrue);
      expect(sentText(), isEmpty);
    });

    test('does neither for a guest with none left', () async {
      await signInAs(anonymous: true);
      SharedPreferences.setMockInitialValues({
        'guest_imports_used_uid-1': ['a', 'b', 'c'],
      });
      final result = await read();

      expect(result.aiNotRead, AiNotRead.quotaUsed);
      expect(result.aiCouldRead, isFalse);
      expect(sentText(), isEmpty);
    });
  });

  group('the AI read of a paste (BUT-2625)', () {
    const paste = 'Räksallad som mormor gjorde den på midsommar';

    Future<ImportResult> read() async =>
        ImportRegistrations.pastedTextAi(userScope).import(paste);

    test('goes to the server with AI consent', () async {
      await signInAs(anonymous: false);
      await read();
      expect((platform.sent.single as Map)['text'], paste);
    });

    test('sends nothing without AI consent', () async {
      await signInAs(anonymous: false);
      consent.ai = false;
      final r = await read();
      expect(platform.sent, isEmpty);
      expect(AiNotRead.of(r.metadata), AiNotRead.consentMissing);
    });

    test('the import manager the module builds sends it too', () async {
      await signInAs(anonymous: false);
      final recipes = _Recipes();
      when(() => recipes.personal).thenReturn(_Personal());
      await userScope.unregister<UnifiedRecipeService>();
      userScope.registerSingleton<UnifiedRecipeService>(recipes);

      await userScope<ImportManager>().autoParseMulti(
        paste,
        aiWhenFewIngredients: true,
      );

      expect(
        platform.sent.whereType<Map>().where((m) => m['text'] == paste),
        hasLength(1),
      );
    });

    test('sends nothing for a guest whose three imports were used before the '
        'app started', () async {
      await signInAs(anonymous: true);
      SharedPreferences.setMockInitialValues({
        'guest_imports_used_uid-1': ['a', 'b', 'c'],
      });
      // A guest with none left is not asked for a consent that buys nothing.
      consent.ai = false;

      final r = await read();

      expect(platform.sent, isEmpty);
      expect(AiNotRead.of(r.metadata), AiNotRead.quotaUsed);
    });

    test('sends a guest\'s paste until the three imports are used', () async {
      await signInAs(anonymous: true);
      await read();
      expect(platform.sent, hasLength(1));

      final session = userScope<GuestImportSession>();
      for (var i = 0; i < GuestImportSession.maxImports; i++) {
        session.begin();
        await session.recordSuccess();
      }
      platform.sent.clear();
      await read();
      expect(platform.sent, isEmpty);
    });
  });
}
