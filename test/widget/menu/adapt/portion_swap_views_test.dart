/// A swap on one person's portion (BUT-2488 del 5): the list, the calendar
/// mark and the dish sheet say whose it is, and "Till" decides whether the
/// card swaps for that person or for everyone.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/adapt/adapt_cards.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';

import '../../../unit/viewmodels/menu/dish_swap_fixtures.dart';
import 'adapt_harness.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

const _elsa = (
  group: 0,
  self: false,
  names: ['Elsa'],
  unnamed: 0,
  nth: 1,
  portions: 1,
  total: 4,
);

final _monday = DateTime(2026, 12, 7);

EntryVariant _portion() => EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(dish().core.ingredients[0]),
  chosen: '2 dl havregrädde',
  kind: EntryVariantKind.portionSwap,
  reasonKey: 'mjölk',
);

final _entry = WeeklyMenuPlanEntry(
  id: 'e1',
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: 'r-gryta',
  recipeTitle: 'Lasagne',
  variants: [_portion()],
);

void main() {
  late _MockVm vm;

  setUp(() {
    vm = _MockVm();
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.isRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.resolveForNavigation(any())).thenReturn(dish());
    when(
      () => vm.variantsToShow(_entry, recipe: any(named: 'recipe')),
    ).thenReturn([_portion().sharedBy(_elsa)]);
  });

  testWidgets('the list names the swap and whose it is', (tester) async {
    await tester.pumpWidget(
      adaptApp(
        Builder(
          builder: (context) => weekMealRowMeta(
            context,
            vm: vm,
            plan: WeeklyMenuPlan(
              id: 'w',
              userId: 'u1',
              weekStartDate: _monday,
              entries: [_entry],
              createdAt: _monday,
              updatedAt: _monday,
            ),
            entry: _entry,
            roster: const [],
          )!,
        ),
      ),
    );

    expect(find.text('Havregrädde åt Elsa'), findsOneWidget);
  });

  testWidgets('the list says there is a swap in a recipe not read here', (
    tester,
  ) async {
    when(() => vm.resolveForNavigation(any())).thenReturn(null);
    await tester.pumpWidget(
      adaptApp(
        Builder(
          builder: (context) => weekMealRowMeta(
            context,
            vm: vm,
            plan: WeeklyMenuPlan(
              id: 'w',
              userId: 'u1',
              weekStartDate: _monday,
              entries: [_entry],
              createdAt: _monday,
              updatedAt: _monday,
            ),
            entry: _entry,
            roster: const [],
          )!,
        ),
      ),
    );

    expect(find.text('bytt i rätten'), findsOneWidget);
  });

  test('the calendar marks a dish with a swap on one portion', () {
    expect(entryHasSwap(vm, _entry), isTrue);

    // Left out at its meal, so nothing to mark.
    when(
      () => vm.variantsToShow(_entry, recipe: any(named: 'recipe')),
    ).thenReturn(const []);
    expect(entryHasSwap(vm, _entry), isFalse);
  });

  testWidgets('the dish sheet says to cook the portion separately', (
    tester,
  ) async {
    final swaps = ShownSwaps.all(dish(), [_portion().sharedBy(_elsa)]);
    await tester.pumpWidget(
      adaptApp(
        DishSheet(
          title: 'Lasagne',
          subtitle: 'måndag',
          showWhoEats: false,
          swaps: swaps,
          loadSuggestions: () async => const SwapOffer([]),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Havregrädde åt Elsa'), findsOneWidget);
    expect(
      find.text('Laga Elsas portion separat, använd rena redskap'),
      findsOneWidget,
    );
  });

  test('the genitive and the reminder name only one person alone', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('sv'));
    expect(genitive(l10n, 'Elsa'), 'Elsas');
    expect(genitive(l10n, 'Jonas'), 'Jonas');
    expect(genitive(l10n, 'Alex'), 'Alex');

    String? line(List<PortionShare?> shares) => apartLine(l10n, [
      for (final share in shares)
        ShownSwap(
          index: 0,
          name: 'a',
          row: 'a',
          original: 'b',
          originalRow: 'b',
          onPortion: true,
          share: share,
        ),
    ]);
    const me = (
      group: 0,
      self: true,
      names: <String>[],
      unnamed: 0,
      nth: 1,
      portions: 1,
      total: 4,
    );
    expect(line([me]), 'Laga din portion separat, använd rena redskap');
    const other = 'Laga portionen med bytet separat, använd rena redskap';
    expect(line([_elsa, me]), other);
    expect(line([null]), other);
  });

  test('two people nobody may name are told apart in words', () async {
    PortionShare share(int unnamed, int nth) => (
      group: nth - 1,
      self: false,
      names: const [],
      unnamed: unnamed,
      nth: nth,
      portions: unnamed,
      total: 6,
    );
    final sv = await AppLocalizations.delegate.load(const Locale('sv'));
    expect(
      [
        for (final s in [share(1, 1), share(1, 2), share(1, 3)])
          shareWho(sv, s),
      ],
      ['en i hushållet', 'en annan i hushållet', 'en i hushållet (3)'],
    );
    expect(shareWho(sv, share(2, 1)), '2 i hushållet');
    expect(shareWho(sv, share(2, 2)), '2 andra i hushållet');
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(shareWho(en, share(1, 2)), 'another person in the household');
  });

  group('the card', () {
    late SwapRig rig;
    Map<int, Set<String>>? sent;
    var used = 0;

    Future<void> pumpCard(WidgetTester tester) async {
      sent = null;
      used = 0;
      tester.view.physicalSize = const Size(400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late AdaptDishViewModel model;
      await tester.runAsync(() async {
        rig = await SwapRig.create();
        final base = await rig.dish('r', [
          '600 g kycklingfilé',
          '4 dl ris',
        ]);
        model = AdaptDishViewModel(
          recipe: base.copyWith(
            instructions: ['Koka riset.', 'Stek kycklingen.'],
          ),
          variants: const [],
          adaptations: rig.adaptations,
          avoided: () async => UserAllergenPreferences.none.copyWith(
            trackedDietary: {'vegetarisk'},
          ),
          pantry: () async => const [],
          search: (_) async => const [],
          meal: () async => (
            eaters: const [
              PortionEater(
                memberId: 'e',
                allergens: {},
                diets: {'vegetarisk'},
                name: 'Elsa',
              ),
            ],
            people: 4,
            cooked: 4,
          ),
        );
        await model.load();
      });
      addTearDown(() => rig.dispose());
      addTearDown(model.dispose);
      await tester.pumpWidget(
        adaptApp(
          AdaptCards(
            vm: model,
            onUse: (swaps, back, {portionFor}) {
              used++;
              sent = portionFor;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vegetarisk'));
      await tester.pumpAndSettle();
    }

    final use = find.byKey(const ValueKey('adapt-use-vegetarisk'));

    testWidgets('"Till" is a quiet line and its choices stand close', (
      tester,
    ) async {
      await pumpCard(tester);

      expect(find.text('Till'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Alla')).dy -
            tester.getTopLeft(find.text('Bara Elsa')).dy,
        lessThan(64),
      );
    });

    testWidgets('is for the person until "Alla" is picked', (tester) async {
      await pumpCard(tester);

      expect(find.text('Bara Elsa'), findsOneWidget);
      expect(find.textContaining(' till Elsa'), findsOneWidget);
      expect(
        find.text('Laga Elsas portion separat, använd rena redskap.'),
        findsOneWidget,
      );
      await tester.tap(use);
      expect(used, 1);
      expect(sent, {
        0: {'vegetarisk'},
      });

      expect(find.textContaining('150 g kycklingfilé'), findsOneWidget);
      await tester.tap(find.text('Alla'));
      await tester.pumpAndSettle();
      expect(find.textContaining(' till Elsa'), findsNothing);
      expect(find.textContaining('600 g kycklingfilé'), findsOneWidget);
      expect(find.textContaining('portion separat'), findsNothing);
      await tester.tap(use);
      expect(used, 2);
      expect(sent, isNull);
    });
  });
}
