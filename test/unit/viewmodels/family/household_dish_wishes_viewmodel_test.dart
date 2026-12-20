/// Hushållet del 6b: the wishes page and the "Önska en rätt" sheet read and
/// write through the service, one read when the page opens, and word every
/// refusal the way the view shows it.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/viewmodels/family/household_dish_wishes_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _MockService extends Mock implements HouseholdDishWishService {}

const _hid = 'h1';
const _me = 'malin';
const DishWishRecipe _lasagne = (
  ownerId: 'erik',
  recipeId: 'r1',
  title: 'Lasagne',
);

HouseholdDishWish _wish(
  String owner,
  String recipe, {
  List<String> votes = const ['erik'],
  List<String> profiles = const [],
  String? proposedBy = 'erik',
}) => HouseholdDishWish(
  id: HouseholdDishWish.idFor(owner, recipe),
  recipeId: recipe,
  recipeOwnerId: owner,
  recipeTitle: 'Rätt $recipe',
  proposedBy: proposedBy,
  votedInBy: votes,
  forProfileIds: profiles,
  createdAt: DateTime(2026, 12, 20),
);

HouseholdRosterMember _member(
  String id,
  String name, {
  bool child = false,
}) => HouseholdRosterMember(
  memberId: id,
  type: child ? HouseholdMemberType.profile : HouseholdMemberType.user,
  displayName: name,
  isMinor: child,
);

void main() {
  late _MockService service;

  HouseholdDishWishesViewModel build({bool adult = true}) =>
      HouseholdDishWishesViewModel(
        householdId: _hid,
        currentUserId: _me,
        isAdult: adult,
        roster: [
          _member(_me, 'Malin'),
          _member('erik', 'Erik'),
          _member('elsa', 'Elsa', child: true),
        ],
        service: service,
      );

  setUpAll(() => registerFallbackValue(_lasagne));
  setUp(() => service = _MockService());

  group('load', () {
    test(
      'reads once, shows the wishes in the service order and is loaded',
      () async {
        final wishes = [_wish('erik', 'a'), _wish('erik', 'b')];
        when(() => service.list(_hid)).thenAnswer((_) async => wishes);
        final vm = build();
        final states = <bool>[];
        vm.addListener(() => states.add(vm.isLoading));

        await vm.load();

        expect(vm.wishes, wishes);
        expect(vm.loaded, isTrue);
        expect(vm.hasError, isFalse);
        expect(states.first, isTrue, reason: 'loading is shown while it reads');
        expect(vm.isLoading, isFalse);
        verify(() => service.list(_hid)).called(1);
      },
    );

    test('an empty household is loaded with no wishes', () async {
      when(() => service.list(_hid)).thenAnswer((_) async => const []);
      final vm = build();
      await vm.load();
      expect(vm.loaded, isTrue);
      expect(vm.wishes, isEmpty);
    });

    test('a failed read says the wishes could not be fetched and a retry '
        'reads again', () async {
      when(() => service.list(_hid)).thenThrow(StateError('read failed'));
      final vm = build();
      await vm.load();

      expect(vm.hasError, isTrue);
      expect(vm.error, 'Önskningarna kunde inte hämtas');
      expect(vm.loaded, isFalse);
      expect(vm.isLoading, isFalse);

      when(() => service.list(_hid)).thenAnswer((_) async => [_wish('a', 'b')]);
      await vm.load();
      expect(vm.hasError, isFalse);
      expect(vm.loaded, isTrue);
      expect(vm.wishes, hasLength(1));
    });
  });

  group('hearts', () {
    test(
      'a heart is put on at once and counts, then taken off again',
      () async {
        final wish = _wish('erik', 'a');
        when(() => service.list(_hid)).thenAnswer((_) async => [wish]);
        when(() => service.toggleMyHeart(_hid, any())).thenAnswer(
          (_) async => DishWishHeartOutcome.hearted,
        );
        final vm = build();
        await vm.load();
        expect(vm.iHeart(vm.wishes.single), isFalse);

        expect(await vm.toggleHeart(wish), DishWishResult.done);
        expect(vm.iHeart(vm.wishes.single), isTrue);
        expect(vm.wishes.single.heartCount, 2);

        when(() => service.toggleMyHeart(_hid, any())).thenAnswer(
          (_) async => DishWishHeartOutcome.unhearted,
        );
        expect(await vm.toggleHeart(vm.wishes.single), DishWishResult.done);
        expect(vm.iHeart(vm.wishes.single), isFalse);
        expect(vm.wishes.single.heartCount, 1);
        final recipe = verify(
          () => service.toggleMyHeart(_hid, captureAny()),
        ).captured;
        expect(recipe.first, (ownerId: 'erik', recipeId: 'a', title: 'Rätt a'));
      },
    );

    test('taking off the last heart removes the wish from the list', () async {
      final wish = _wish('erik', 'a', votes: const [_me]);
      when(() => service.list(_hid)).thenAnswer((_) async => [wish]);
      when(() => service.toggleMyHeart(_hid, any())).thenAnswer(
        (_) async => DishWishHeartOutcome.deleted,
      );
      final vm = build();
      await vm.load();
      await vm.toggleHeart(wish);
      expect(vm.wishes, isEmpty);
    });

    test(
      'a heart that lifts a wish level with the first reorders the list',
      () async {
        final a = _wish('erik', 'a');
        final b = _wish('erik', 'b', votes: const ['erik', 'x']);
        when(() => service.list(_hid)).thenAnswer((_) async => [b, a]);
        when(() => service.toggleMyHeart(_hid, any())).thenAnswer(
          (_) async => DishWishHeartOutcome.hearted,
        );
        final vm = build();
        await vm.load();
        expect(vm.wishes.map((w) => w.recipeId), ['b', 'a']);
        await vm.toggleHeart(a);
        expect(vm.wishes.map((w) => w.recipeId), ['a', 'b']);
      },
    );

    test('offline and a full household are answered, not thrown', () async {
      final vm = build();
      when(
        () => service.toggleMyHeart(_hid, any()),
      ).thenThrow(const DishWishOfflineException());
      expect(await vm.toggleHeart(_wish('erik', 'a')), DishWishResult.offline);

      when(
        () => service.create(_hid, any()),
      ).thenThrow(const DishWishCapReachedException());
      expect(await vm.wish(_lasagne), DishWishResult.full);
      expect(vm.wishes, isEmpty);
    });

    test(
      'another failure is answered as failed with a worded message',
      () async {
        final vm = build();
        when(() => service.create(_hid, any())).thenThrow(StateError('boom'));
        expect(await vm.wish(_lasagne), DishWishResult.failed);
        expect(vm.actionError, isNotEmpty);
      },
    );
  });

  group('wishing', () {
    test('a new wish for me is on the list with my heart', () async {
      when(
        () => service.create(_hid, any()),
      ).thenAnswer((_) async => DishWishHeartOutcome.created);
      final vm = build();
      expect(await vm.wish(_lasagne), DishWishResult.done);

      expect(vm.wishes.single.recipeTitle, 'Lasagne');
      expect(vm.wishes.single.votedInBy, [_me]);
      verify(() => service.create(_hid, _lasagne)).called(1);
    });

    test('an adult wishes for a child: the child\'s heart, not mine', () async {
      when(
        () => service.addChildHeart(_hid, any(), 'elsa'),
      ).thenAnswer((_) async => DishWishHeartOutcome.created);
      final vm = build();
      await vm.wish(_lasagne, forProfileId: 'elsa');

      expect(vm.wishes.single.forProfileIds, ['elsa']);
      expect(vm.wishes.single.votedInBy, isEmpty);
      expect(vm.iHeart(vm.wishes.single), isFalse);
      verifyNever(() => service.create(any(), any()));
    });

    test('children are the roster\'s diner profiles', () {
      expect(build().children.map((c) => c.displayName), ['Elsa']);
    });
  });

  group('names', () {
    test('"Elsa och Erik": the proposer first, children by profile, me as '
        'dig', () {
      final vm = build();
      final wish = _wish(
        'erik',
        'a',
        votes: const [_me, 'erik'],
        profiles: const ['elsa'],
      );
      expect(
        vm.namesFor(wish, you: 'dig', and: ' och '),
        'Erik, dig och Elsa',
      );
    });

    test('a member who left the roster gives no name, and none at all gives '
        'null', () {
      final vm = build();
      expect(
        vm.namesFor(
          _wish('x', 'a', votes: const ['gone'], proposedBy: null),
          you: 'dig',
          and: ' och ',
        ),
        isNull,
      );
    });
  });

  group('candidates', () {
    final mine = RecipeFactory.build(id: 'm1', title: 'Pannkakor');
    final eriks = RecipeFactory.build(
      id: 'e1',
      title: 'Kycklinggryta',
      createdBy: 'erik',
    );

    test('an adult is offered own and shared recipes, by title, without a '
        'dish already in the week', () {
      final vm = build();
      final planned = HouseholdDishWishesViewModel.plannedIds(
        WeeklyMenuPlan(
          id: 'p',
          userId: _me,
          householdId: _hid,
          weekStartDate: DateTime(2026, 12, 21),
          entries: [
            WeeklyMenuPlanEntry(
              id: 'x',
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'm1',
              recipeTitle: 'Pannkakor',
            ),
          ],
          createdAt: DateTime(2026, 12, 20),
          updatedAt: DateTime(2026, 12, 20),
        ),
        _me,
      );
      final all = vm.candidates(own: [mine], shared: [eriks]);
      expect(all.map((c) => c.recipe.title), ['Kycklinggryta', 'Pannkakor']);
      expect(all.first.wish.ownerId, 'erik');
      expect(all.last.wish.ownerId, _me);

      final left = vm.candidates(
        own: [mine],
        shared: [eriks],
        planned: planned,
      );
      expect(left.map((c) => c.recipe.title), ['Kycklinggryta']);
    });

    test('a teen is offered only their own recipes', () {
      final vm = build(adult: false);
      expect(
        vm.candidates(own: [mine], shared: [eriks]).map((c) => c.recipe.id),
        ['m1'],
      );
    });

    test('the search finds by the shared recipe search rule', () {
      final vm = build();
      expect(
        vm
            .candidates(own: [mine], shared: [eriks], query: 'kyckling')
            .map((c) => c.recipe.id),
        ['e1'],
      );
    });
  });

  test(
    'a wish made while the clock stands still is dated by the clock',
    () async {
      final at = DateTime(2026, 12, 21, 9);
      await withClock(Clock.fixed(at), () async {
        when(
          () => service.create(_hid, any()),
        ).thenAnswer((_) async => DishWishHeartOutcome.created);
        final vm = build();
        await vm.wish(_lasagne);
        expect(vm.wishes.single.createdAt, at);
      });
    },
  );
}
