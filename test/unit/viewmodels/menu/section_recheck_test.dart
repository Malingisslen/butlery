// BUT-2553: which dishes stay when a re-roll finds nothing. Another person's
// dish in a shared menu is in no pool of ours, so it is judged on its own.
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/viewmodels/menu/menu_generator/section_recheck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/week_wish_fixtures.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
  });
  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  late MockUserService users;
  setUp(() {
    users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
      ),
    );
  });

  Future<List<String>> kept(
    List<Recipe> current, {
    List<Recipe> pool = const [],
    List<Recipe> library = const [],
  }) async => [
    for (final r in await SectionRecheck.stillAllowed(
      current,
      section: 'middag',
      pool: pool,
      library: library,
      wish: WeekWish.none,
      userService: users,
      presentMemberIds: null,
      allergens: true,
      diets: true,
    ))
      r.id,
  ];

  test('an own dish stays only while the safe pool holds it', () async {
    final mine = safeVeg('mine');
    final out = safeVeg('out');
    expect(await kept([mine, out], pool: [mine], library: [mine, out]), [
      'mine',
    ]);
  });

  test('another person\'s dish is judged by the same allergies', () async {
    expect(await kept([safeVeg('theirs'), cashewWok()]), ['theirs']);
  });

  test('the tags of today decide, not those of the dish on screen', () async {
    final shown = safeVeg('d');
    final now = wishRecipe('d', nuts: TriState.contains);
    expect(await kept([shown], library: [now]), isEmpty);
  });
}
