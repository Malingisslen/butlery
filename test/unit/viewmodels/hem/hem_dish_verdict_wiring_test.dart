/// BUT-2761: Hem judges tonight's dish by the household's allergies through the
/// production wiring, not only through an injected scope.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/models/tagging/tri_state.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/week_wish_fixtures.dart';

const _uid = 'test_user';

class _MenuService extends Mock implements MenuService {}

class _Plans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _Pantry extends Mock implements PantryService {}

class _Permissions extends Mock implements PermissionService {}

class _Analytics extends Fake implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MenuService menuService;
  late MockUnifiedRecipeService recipes;
  late MockUserService users;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(MenuScoringContext.empty);
    registerFallbackValue(<Recipe>[]);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    prod.ServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    menuService = _MenuService();
    when(
      () => menuService.loadLexicon(),
    ).thenAnswer((_) => const CodeLexiconProvider().load());
    when(
      () => menuService.parsePrompt(any(), scope: any(named: 'scope')),
    ).thenAnswer((_) async => null);
    users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
      ),
      uid: _uid,
      useHouseholdAllergens: false,
    );
    when(() => users.attributionDisplayName).thenReturn('T');
    recipes = MockFactory.createUnifiedRecipeService();
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<MenuService>(menuService);
    TestServiceLocator.registerMock<AnalyticsService>(_Analytics());
  });

  void library(List<Recipe> all) => recipes.setRecipeState(
    recipes: all,
    currentUserId: _uid,
    currentUserDisplayName: 'T',
    isInitialized: true,
    isLoading: false,
    error: null,
  );

  test(
    'HemViewModel.fromServices marks a dish the person cannot eat',
    () async {
      final now = clock.now();
      final plan = WeeklyMenuPlan.empty(userId: _uid, date: now).copyWith(
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.fromDateTime(now),
            slot: MealSlot.middag,
            recipeId: 'cur',
            recipeTitle: 'Nu',
          ),
        ],
      );
      final plans = _Plans();
      when(() => plans.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
      );
      final pantry = _Pantry();
      when(() => pantry.getAll(any())).thenAnswer((_) async => const []);
      final permissions = _Permissions();
      when(() => permissions.currentUserId).thenReturn(_uid);
      TestServiceLocator.registerMock<WeeklyMenuPlanService>(plans);
      TestServiceLocator.registerMock<PantryService>(pantry);
      TestServiceLocator.registerMock<PermissionService>(permissions);

      Future<LunchboxVerdict?> verdictFor(TriState nuts) async {
        library([wishRecipe('cur', nuts: nuts)]);
        final vm = HemViewModel.fromServices();
        addTearDown(vm.dispose);
        await vm.load();
        await pumpEventQueue();
        return vm.dishVerdict;
      }

      expect(await verdictFor(TriState.free), isNull);
      expect(await verdictFor(TriState.contains), LunchboxVerdict.unsafe);
    },
  );
}
