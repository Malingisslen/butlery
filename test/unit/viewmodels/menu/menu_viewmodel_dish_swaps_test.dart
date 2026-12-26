/// BUT-2488 on the real MenuViewModel: the dishes a suggestion took with a
/// swap are named, and left out of every menu that carries recipes as written:
/// hand placement, a saved or shared menu and the draft.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_root_actions.dart'
    show menuSignature, weekEntriesForShare;

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'dish_swap_fixtures.dart';
import 'menu_viewmodel_suggestion_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SuggestionRig rig;
  late SwapRig swaps;
  late Recipe cream;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() async {
    swaps = await SwapRig.create();
    TestServiceLocator.registerSingleton<DishAdaptations>(swaps.adaptations);
    cream = await swaps.dish('cream', ['2 dl grädde', '400 g ris']);
    rig = SuggestionRig(cream);
    rig.menuService.parsed = await MenuService(
      lexiconProvider: const CodeLexiconProvider(),
    ).parsePrompt('2 middagar', scope: suggestionWeek);
  });

  tearDown(() {
    rig.vm.dispose();
    swaps.dispose();
  });

  const room = WeekAdmission(swapRoom: 12);

  Future<void> generateSwapped() =>
      rig.generate([rig.soup, cream], admission: room);

  test('are named with their swap and left out of hand placement and of a '
      'menu that carries recipes as written', () async {
    await generateSwapped();

    expect(rig.vm.dishSwaps.keys, ['cream']);
    expect(rig.vm.swapsOn(cream).single.name, 'havregrädde');
    expect(rig.vm.swapsOn(rig.soup), isEmpty);
    expect(menuIds(rig.vm.menu), ['soup', 'cream']);
    expect(menuIds(rig.vm.menuWithoutSwapped), ['soup']);
    expect(menuIds(rig.vm.menuWithoutChoiceAdmitted), ['soup']);
  });

  test('leave no empty meal behind in a menu saved as written', () async {
    await rig.generate([cream], admission: room);

    expect(rig.vm.dishSwaps.keys, ['cream']);
    expect(rig.vm.menuWithoutSwapped, isEmpty);
  });

  test('are not counted among the dishes the allergies hid', () async {
    final cheese = await swaps.dish('cheese', ['2 dl grädde', '400 g ris']);
    rig.setLibrary([rig.soup, cream, cheese]);

    await generateSwapped();

    expect(rig.vm.dishSwaps.keys, ['cream'], reason: 'premise');
    expect(rig.vm.hiddenByFamilyCount, 1, reason: 'cheese is not in the menu');
  });

  test('count as hidden again once they are swapped out', () async {
    final rice = await swaps.dish('rice', ['400 g ris']);
    rig.setLibrary([rig.soup, cream, rice]);
    await generateSwapped();
    expect(rig.vm.hiddenByFamilyCount, 0, reason: 'premise');

    await rig.vm.swapRecipe(cream, 'Middag');

    expect(menuIds(rig.vm.menu), ['soup', 'rice'], reason: 'premise');
    expect(rig.vm.hiddenByFamilyCount, 1);
  });

  test('are left out of the saved menu', () async {
    await generateSwapped();

    expect(
      await rig.vm.saveMenuWithNameAndComment('Vecka', ''),
      isTrue,
    );

    final saved = await TestServiceLocator.get<FirestoreRepository>()
        .collection('menus')
        .get();
    final written = saved.docs.single.data().toString();
    expect(written, contains('soup'));
    expect(written, isNot(contains('cream')));
  });

  test('a menu of nothing else is not saved empty', () async {
    await rig.generate([cream], admission: const WeekAdmission(swapRoom: 12));
    expect(menuIds(rig.vm.menu), ['cream'], reason: 'premise');

    expect(await rig.vm.saveMenuWithNameAndComment('Vecka', ''), isFalse);
  });

  test(
    'come back with the suggestion a cancelled run leaves on screen',
    () async {
      await generateSwapped();
      final before = rig.vm.dishSwaps;
      rig.menuService.next = {
        'Middag': [rig.soup],
      };
      rig.analytics.held = Completer<void>();
      final run = rig.vm.generateMenu('1 middag', scope: suggestionWeek);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(rig.vm.dishSwaps, isEmpty, reason: 'premise');

      rig.vm.cancelGeneration();
      rig.analytics.held!.complete();
      await run;

      expect(rig.vm.dishSwaps, before);
    },
  );

  test('get no day in a shared week, which leaves them out', () async {
    await generateSwapped();
    final plan = WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 4, 6))
        .copyWith(
          entries: [
            for (final (i, r) in rig.vm.menu.values.first.indexed)
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.values[i],
                slot: MealSlot.middag,
                recipeId: r.id,
                recipeTitle: r.title,
              ),
          ],
        );

    final places = weekEntriesForShare(
      plan,
      rig.vm,
      placedSignature: menuSignature(rig.vm.menu),
    );

    expect([for (final p in places) p.recipeId], ['soup']);
  });

  test('are gone with a cleared menu', () async {
    await generateSwapped();
    rig.vm.clearMenu();
    expect(rig.vm.dishSwaps, isEmpty);
  });

  /// A menu with a swapped dish, drafted under a wish that alone refuses that
  /// dish: this person tracks nothing, so the household filter a restore runs
  /// cannot drop it.
  Future<MenuViewModel> draftedWithSwap() async {
    const prompt = '2 middagar, utan mjölk';
    rig.stubTracked({});
    rig.menuService.parsed = await MenuService(
      lexiconProvider: const CodeLexiconProvider(),
    ).parsePrompt(prompt, scope: suggestionWeek);
    final first = rig.newViewModel(draftOwner: 'u1');
    addTearDown(first.dispose);
    await rig.generate(
      [rig.soup, cream],
      admission: room,
      on: first,
      prompt: prompt,
    );
    expect(first.dishSwaps.keys, ['cream'], reason: 'premise');
    return first;
  }

  Future<MenuViewModel> restored() async {
    final next = rig.newViewModel(draftOwner: 'u1');
    addTearDown(next.dispose);
    // The draft is written without being awaited.
    await pumpEventQueue();
    await next.checkForDraft();
    expect(next.pendingDraft, isNotNull, reason: 'premise');
    await next.restoreDraft();
    return next;
  }

  test('a restored draft does not show one without its swap', () async {
    await draftedWithSwap();

    final next = await restored();

    expect(menuIds(next.menu), ['soup']);
    expect(next.swapsOn(cream), isEmpty);
  });

  test('a draft written again after an edit still leaves it out', () async {
    final first = await draftedWithSwap();
    final stew = await swaps.dish('stew', ['400 g ris']);
    rig.setLibrary([rig.soup, cream, stew]);
    await pumpEventQueue();

    final swapped = await first.swapRecipe(rig.soup, 'Middag');
    expect(swapped.recipe!.id, 'stew', reason: 'premise');
    expect(menuIds(first.menu), ['stew', 'cream'], reason: 'premise');

    expect(menuIds((await restored()).menu), ['stew']);
  });

  test('are left out of the menu shared with friends', () async {
    final ops =
        prod.ServiceLocator.get<SocialMenuOperations>()
            as MockSocialMenuOperations;
    when(
      () => ops.shareMenuWithFriends(
        menu: any(named: 'menu'),
        friendUserIds: any(named: 'friendUserIds'),
        message: any(named: 'message'),
        customTitle: any(named: 'customTitle'),
        originalMenuId: any(named: 'originalMenuId'),
      ),
    ).thenAnswer((_) async => true);
    await generateSwapped();

    await rig.vm.saveMenuWithNameAndComment(
      'Vecka',
      '',
      shareWithFriends: true,
      selectedFriendIds: ['friend-1'],
    );

    final shared =
        verify(
              () => ops.shareMenuWithFriends(
                menu: captureAny(named: 'menu'),
                friendUserIds: ['friend-1'],
                message: any(named: 'message'),
                customTitle: 'Vecka',
                originalMenuId: any(named: 'originalMenuId'),
              ),
            ).captured.single
            as Map<String, List<Recipe>>;
    expect(menuIds(shared), ['soup']);
  });
}
