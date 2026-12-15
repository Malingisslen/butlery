// Opening a recipe's comments stamps the "last seen" marker the waiting row
// counts newer comments against; closing them leaves it alone.
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_comments.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';

// The signed-in user TestServiceLocator's permission service answers with.
const _uid = 'test-user-123';
const _recipeId = 'r1';
const _store = RecipeCommentSeenStore();

void main() {
  late MockSocialRecipeViewModel vm;
  final fixed = DateTime(2026, 12, 12, 9);

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestServiceLocator.initialize();
    vm = MockSocialRecipeViewModel();
    when(() => vm.initialize()).thenAnswer((_) async {});
    when(() => vm.refreshComments(any())).thenAnswer((_) async {});
    when(() => vm.startWatchingComments(any())).thenAnswer((_) async {});
    when(() => vm.stopWatchingComments()).thenReturn(null);
    when(() => vm.topLevelComments).thenReturn(const <RecipeComment>[]);
    when(() => vm.comments).thenReturn(const <RecipeComment>[]);
    when(() => vm.commentsError).thenReturn(null);
    when(() => vm.currentUser).thenReturn(null);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  final recipe = Recipe(
    core: RecipeCore(
      id: _recipeId,
      title: 'Pannkakor',
      description: '',
      ingredients: const ['mjöl'],
      instructions: const ['Vispa'],
      mealType: 'Middag',
      timeMinutes: 20,
      portions: 4,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      createdBy: 'u1',
    ),
    type: RecipeType.personal,
  );

  Future<void> pumpComments(
    WidgetTester tester, {
    bool initiallyExpanded = false,
  }) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<SocialRecipeViewModel>.value(
          value: vm,
          child: RecipeDetailComments(
            recipe: recipe,
            initiallyExpanded: initiallyExpanded,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  // SharedPreferences completes on the real event loop, which testWidgets'
  // fake clock does not advance.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }

  Future<DateTime?> lastSeen(WidgetTester tester) =>
      tester.runAsync(() => _store.lastSeen(_uid, _recipeId)).then((v) => v);

  testWidgets('expanding the section stamps the marker with the clock', (
    tester,
  ) async {
    await pumpComments(tester);
    await settle(tester);
    expect(await lastSeen(tester), isNull);

    await withClock(Clock.fixed(fixed), () async {
      await tester.tap(find.text('Kommentarer'));
      await tester.pump();
    });
    await settle(tester);

    expect(await lastSeen(tester), fixed);
  });

  testWidgets('opening already expanded stamps the marker with the clock', (
    tester,
  ) async {
    await withClock(Clock.fixed(fixed), () async {
      await pumpComments(tester, initiallyExpanded: true);
    });
    await settle(tester);

    expect(await lastSeen(tester), fixed);
  });

  testWidgets('collapsing the section does not move the marker', (
    tester,
  ) async {
    await withClock(Clock.fixed(fixed), () async {
      await pumpComments(tester, initiallyExpanded: true);
    });
    await settle(tester);
    expect(await lastSeen(tester), fixed);

    await withClock(Clock.fixed(fixed.add(const Duration(hours: 2))), () async {
      await tester.tap(find.text('Kommentarer'));
      await tester.pump();
    });
    await settle(tester);

    expect(find.byType(RecipeDetailComments), findsOneWidget);
    expect(await lastSeen(tester), fixed);
  });
}
