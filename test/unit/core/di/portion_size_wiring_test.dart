/// Portionsstorlek (Malin 2026-12-20): the DI wiring. SocialModule builds
/// NutritionService with the signed-in profile's portion size
/// (`portionSizeFromProfile`), read at each summary. The service and
/// calculator suites inject their own closure, so only this test sees what
/// the container binds.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/social_module.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockAuth extends Mock implements AuthRepository {}

class _MockAudit extends Mock implements FirebaseAuditRepository {}

/// A profile reader whose notifications are real, as UserService's are.
class _Profiles extends ChangeNotifier implements OwnProfileReader {
  UserProfile? profile;

  void load(UserProfile? value) {
    profile = value;
    notifyListeners();
  }

  @override
  UserProfile? get currentUserProfile => profile;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserProfile _profile(PortionSize size) => UserProfile(
  uid: 'u1',
  displayName: 'Anna',
  email: 'a@example.com',
  joinedAt: DateTime(2020),
  lastActiveAt: DateTime(2020),
  portionSize: size,
);

Recipe _pastaRecipe() => Recipe(
  type: RecipeType.personal,
  core: RecipeCore(
    id: 'r1',
    title: 'Pasta',
    description: '',
    ingredients: const ['4 port pasta'],
    structuredIngredients: const [
      RecipeIngredient(
        amount: 4,
        unit: 'port',
        name: 'pasta',
        raw: '4 port pasta',
      ),
    ],
    instructions: const [],
    mealType: 'Middag',
    portions: 4,
  ),
);

void main() {
  late GetIt container;
  late _Profiles profiles;

  setUpAll(() async {
    // The household repository reaches `FirebaseFirestore.instance` when
    // built; with no signed-in user here the service never reads through it.
    TestWidgetsFlutterBinding.ensureInitialized();
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  setUp(() {
    ServiceLocator.reset();
    container = GetIt.asNewInstance();
    profiles = _Profiles();
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    container
      ..registerSingleton<OwnProfileReader>(profiles)
      ..registerSingleton<FeatureFlagService>(flags)
      ..registerSingleton<AuthRepository>(_MockAuth())
      ..registerSingleton<FirebaseAuditRepository>(_MockAudit());
  });

  tearDown(() => container.reset());

  test('NutritionService from the user scope follows the profile\'s portion '
      'size at each summary', () async {
    await SocialModule().configureUserScope(container);
    final service = container<NutritionService>();

    profiles.load(_profile(PortionSize.normal));
    final normal = await service.summarize(_pastaRecipe());
    expect(normal.lines.single.grams, closeTo(300, 1e-9));

    profiles.load(_profile(PortionSize.large));
    final large = await service.summarize(_pastaRecipe());
    expect(large.lines.single.grams, closeTo(390, 1e-9));
    expect(large.lines.single.portionSized, isTrue);
  });
}
