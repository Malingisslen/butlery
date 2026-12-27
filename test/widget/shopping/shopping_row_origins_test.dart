import 'dart:ui' show CheckedState;
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_item_tiles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/shopping/shopping_row.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

ShoppingItemOrigin _o(
  String id,
  String name, {
  DayOfWeek? day = DayOfWeek.mon,
  ShoppingOriginMeal? meal = ShoppingOriginMeal.middag,
  double? amount = 1,
  String unit = 'dl',
  String? insteadOf,
}) => ShoppingItemOrigin(
  recipeId: id,
  recipeName: name,
  day: day,
  meal: meal,
  amount: amount,
  unit: unit,
  insteadOf: insteadOf,
);

UnifiedShoppingItem _item(
  List<ShoppingItemOrigin> origins, {
  ShoppingRowPantryMark? mark,
  List<({double amount, String unit})> extras = const [],
  double amount = 3,
  String unit = 'dl',
  String? note,
  bool bought = false,
}) => UnifiedShoppingItem(
  id: 'i1',
  name: 'Grädde',
  amount: amount,
  unit: unit,
  category: 'Mejeri',
  bought: bought,
  note: note,
  origins: ShoppingItemOrigins.of(origins, extraAmounts: extras),
  pantryMark: mark,
);

void main() {
  setUpAll(() => initializeDateFormatting('sv'));

  Future<void> pump(
    WidgetTester tester,
    UnifiedShoppingItem item, {
    String? week,
    VoidCallback? onTap,
    ThemeData? theme,
    double width = 360,
    double textScale = 1,
    List<String>? log,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(textScale),
        ),
        child: createLocalizedTestApp(
          child: ShoppingItemTile(
            item: item,
            week: week,
            isCompleted: item.bought,
            onItemTap: (_) => log?.add('tick'),
            onEditItem: (_) {},
            onDeleteItem: (_) {},
            visualIndex: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row2(String text) => find.text(text);

  group('row 2', () {
    testWidgets('one dish: amount · dish', (tester) async {
      await pump(tester, _item([_o('a', 'Kycklinggryta')]));
      expect(row2('3 dl · Kycklinggryta'), findsOneWidget);
    });

    testWidgets('two dishes are both named', (tester) async {
      await pump(tester, _item([_o('a', 'Kycklinggryta'), _o('b', 'Tacos')]));
      expect(row2('3 dl · Kycklinggryta, Tacos'), findsOneWidget);
    });

    testWidgets('three dishes: two names and how many more', (tester) async {
      await pump(
        tester,
        _item([_o('a', 'Kycklinggryta'), _o('b', 'Tacos'), _o('c', 'Pasta')]),
      );
      expect(row2('3 dl · Kycklinggryta, Tacos + 1 till'), findsOneWidget);
      expect(find.textContaining('recept'), findsNothing);
    });

    testWidgets('a dish on two days counts once', (tester) async {
      await pump(
        tester,
        _item([_o('a', 'Tacos'), _o('a', 'Tacos', day: DayOfWeek.wed)]),
      );
      expect(row2('3 dl · Tacos'), findsOneWidget);
    });

    testWidgets('dishes left out by the cap count in "till"', (tester) async {
      final origins = [for (var i = 0; i < 12; i++) _o('r$i', 'Rätt $i')];
      await pump(tester, _item(origins));
      expect(row2('3 dl · Rätt 0, Rätt 1 + 10 till'), findsOneWidget);
    });

    testWidgets('the amount moves off the name line', (tester) async {
      await pump(tester, _item([_o('a', 'Tacos')]));
      expect(find.text('Grädde'), findsOneWidget);
      expect(find.text('Grädde 3 dl'), findsNothing);
    });
  });

  group('row 3', () {
    testWidgets('the old maybeAtHome mark shows no badge (BUT-2491)', (
      tester,
    ) async {
      await pump(
        tester,
        _item([_o('a', 'Tacos')], mark: ShoppingRowPantryMark.maybeAtHome),
      );
      expect(find.text('Kanske hemma'), findsNothing);
      expect(find.text('3 dl · Tacos'), findsOneWidget);
    });

    testWidgets('checkDate', (tester) async {
      await pump(
        tester,
        _item([_o('a', 'Tacos')], mark: ShoppingRowPantryMark.checkDate),
      );
      expect(find.text('Kolla datum'), findsOneWidget);
    });

    testWidgets('a swap goes before the pantry mark, one badge only', (
      tester,
    ) async {
      for (final mark in [null, ...ShoppingRowPantryMark.values]) {
        await pump(
          tester,
          _item([_o('a', 'Kladdkaka', insteadOf: 'smör')], mark: mark),
        );
        expect(find.text('I stället för smör'), findsOneWidget);
        expect(find.text('Kanske hemma'), findsNothing);
        expect(find.text('Kolla datum'), findsNothing);
      }
    });

    testWidgets('a row only partly a swap keeps the pantry mark', (
      tester,
    ) async {
      await pump(
        tester,
        _item([
          _o('a', 'Kladdkaka', insteadOf: 'smör'),
          _o('b', 'Tacos'),
        ], mark: ShoppingRowPantryMark.checkDate),
      );
      expect(find.textContaining('I stället för'), findsNothing);
      expect(find.text('Kolla datum'), findsOneWidget);
    });

    testWidgets('a bought swap has no badge', (tester) async {
      await pump(
        tester,
        _item(
          [_o('a', 'Kladdkaka', insteadOf: 'smör')],
          mark: ShoppingRowPantryMark.maybeAtHome,
          bought: true,
        ),
      );
      expect(find.textContaining('I stället för'), findsNothing);
      expect(find.text('Kanske hemma'), findsNothing);
    });

    testWidgets('no mark, no badge row', (tester) async {
      await pump(tester, _item([_o('a', 'Tacos')]));
      expect(find.text('Kanske hemma'), findsNothing);
      expect(find.text('Kolla datum'), findsNothing);
    });
  });

  group('no origins', () {
    testWidgets('renders as before: amount after the name, note kept', (
      tester,
    ) async {
      final item = UnifiedShoppingItem(
        id: 'x',
        name: 'Mjölk',
        amount: 1,
        unit: 'l',
        category: 'Mejeri',
        note: 'Ekologisk',
      );
      await pump(tester, item);
      expect(find.text('Mjölk 1 l'), findsOneWidget);
      expect(find.text('Ekologisk'), findsOneWidget);
      expect(find.byKey(ShoppingRow.detailsTapKey), findsNothing);
      expect(find.byKey(ShoppingRow.boxTapKey), findsNothing);
    });
  });

  group('taps', () {
    testWidgets('row 2 opens the sheet and never ticks off', (tester) async {
      final log = <String>[];
      await pump(tester, _item([_o('a', 'Tacos')]), log: log);
      await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
      await tester.pumpAndSettle();
      expect(log, isEmpty);
      expect(find.text('Till de här rätterna'), findsOneWidget);
    });

    testWidgets('a dish in the later of two weeks is named by its date '
        '(BUT-2548)', (tester) async {
      final item = _item([_o('a', 'Tacos'), _o('b', 'Gryta')]);
      ShoppingItemOrigin inWeek(int i, String week, DayOfWeek day) =>
          ShoppingItemOrigin(
            recipeId: '$i',
            recipeName: 'Rätt $i',
            day: day,
            meal: ShoppingOriginMeal.middag,
            week: week,
          );
      await pump(
        tester,
        item.copyWith(
          origins:
              ShoppingItemOrigins.of([
                inWeek(1, '2026-W53', DayOfWeek.wed),
                inWeek(2, '2027-W01', DayOfWeek.wed),
              ]).withWeeks(
                week: '2026-W53',
                lastWeek: '2027-W01',
                sent: ShoppingWeeks.of('2026-W53', '2027-W01'),
              ),
        ),
      );
      await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
      await tester.pumpAndSettle();
      expect(find.text('Onsdag · Middag'), findsOneWidget);
      expect(find.text('Ons 6 jan · Middag'), findsOneWidget);
    });

    testWidgets('the badge row is the same target', (tester) async {
      final log = <String>[];
      await pump(
        tester,
        _item([_o('a', 'Tacos')], mark: ShoppingRowPantryMark.checkDate),
        log: log,
      );
      await tester.tap(find.text('Kolla datum'));
      await tester.pumpAndSettle();
      expect(log, isEmpty);
      expect(find.text('Till de här rätterna'), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('row 2 alone is a 48 px tall target at text x$scale, '
          'and its lower edge still opens the sheet', (tester) async {
        final log = <String>[];
        await pump(
          tester,
          _item([_o('a', 'Tacos')]),
          textScale: scale,
          log: log,
        );
        final target = tester.getRect(find.byKey(ShoppingRow.detailsTapKey));
        expect(target.height, greaterThanOrEqualTo(48));
        // 46 below the top is inside a 48 tall target and past a ~28 tall
        // one, so only a target that really is 48 tall catches the tap.
        await tester.tapAt(Offset(target.center.dx, target.top + 46));
        await tester.pumpAndSettle();
        expect(log, isEmpty);
        expect(find.text('Till de här rätterna'), findsOneWidget);
      });
    }

    testWidgets('the name ticks off and never opens the sheet', (tester) async {
      final log = <String>[];
      await pump(tester, _item([_o('a', 'Tacos')]), log: log);
      await tester.tap(find.text('Grädde'));
      await tester.pumpAndSettle();
      expect(log, ['tick']);
      expect(find.text('Till de här rätterna'), findsNothing);
    });

    testWidgets('the box is 48 wide, as tall as the row, and ticks off', (
      tester,
    ) async {
      final log = <String>[];
      await pump(
        tester,
        _item([_o('a', 'Tacos')], mark: ShoppingRowPantryMark.checkDate),
        log: log,
      );
      final box = tester.getRect(find.byKey(ShoppingRow.boxTapKey));
      final row = tester.getRect(find.byType(ShoppingRow));
      expect(box.width, 48);
      expect(box.height, closeTo(row.height - 1, 1.5));
      // Low in the target, level with row 2.
      await tester.tapAt(Offset(box.center.dx, box.bottom - 4));
      await tester.pumpAndSettle();
      expect(log, ['tick']);
      expect(find.text('Till de här rätterna'), findsNothing);
    });

    testWidgets('the long-press sheet has "Visa rätterna"', (tester) async {
      await pump(tester, _item([_o('a', 'Tacos')]));
      await tester.longPress(find.text('Grädde'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visa rätterna').last);
      await tester.pumpAndSettle();
      expect(find.text('Till de här rätterna'), findsOneWidget);
    });

    testWidgets('semantics: two distinct tap nodes', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await pump(tester, _item([_o('a', 'Tacos')]));
        final tick = tester.getSemantics(
          find.bySemanticsLabel(RegExp('^Bocka av')),
        );
        final show = tester.getSemantics(
          find.bySemanticsLabel(RegExp('^Visa rätterna')),
        );
        expect(tick.id, isNot(show.id));
        for (final node in [tick, show]) {
          expect(node.getSemanticsData().hasAction(SemanticsAction.tap), true);
        }
        expect(
          show.getSemanticsData().flagsCollection.isButton,
          true,
          reason: '"Visa rätterna" is a button',
        );
        expect(
          tick.getSemanticsData().flagsCollection.isChecked,
          CheckedState.isFalse,
        );
      } finally {
        handle.dispose();
      }
    });
  });

  group('sheet', () {
    testWidgets('names the item with a capital, as its row does', (
      tester,
    ) async {
      await pump(
        tester,
        _item([_o('a', 'Tacos')]).copyWith(name: 'kycklingfilé'),
      );
      await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
      await tester.pumpAndSettle();
      expect(find.text('Kycklingfilé · 1 rätt'), findsOneWidget);
    });

    testWidgets('lists entries, extras, more; a dish counts once', (
      tester,
    ) async {
      final origins = [
        _o('a', 'Tacos', amount: 2),
        _o('a', 'Tacos', day: DayOfWeek.wed, meal: ShoppingOriginMeal.lunchbox),
        _o('b', 'Lasagne', day: null, meal: null),
        _o('c', 'Pasta'),
      ];
      await pump(
        tester,
        _item(origins, extras: [(amount: 2, unit: 'msk')]),
      );
      await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
      await tester.pumpAndSettle();
      expect(find.text('Grädde · 3 rätter'), findsOneWidget);
      expect(find.text('Måndag · Middag'), findsWidgets);
      expect(find.text('Onsdag, matlåda'), findsOneWidget);
      expect(find.text('Från receptet, utan dag'), findsOneWidget);
      expect(find.text('Går inte att räkna ihop med mängden'), findsOneWidget);
      expect(find.text('2 msk'), findsOneWidget);
    });

    testWidgets('+ N fler when entries were left out', (tester) async {
      final origins = [for (var i = 0; i < 10; i++) _o('r$i', 'Rätt $i')];
      await pump(tester, _item(origins));
      await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
      await tester.pumpAndSettle();
      expect(find.text('+ 2 fler'), findsOneWidget);
    });
  });

  group('layout', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('a long swap wraps at 360 px, text x$scale', (tester) async {
        await pump(
          tester,
          _item([
            _o('a', 'Kladdkaka', insteadOf: 'laktosfri vispgrädde från Skåne'),
          ]),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(
          find.text('I stället för laktosfri vispgrädde från Skåne'),
          findsOneWidget,
        );
      });
    }

    final long = _item(
      [
        _o('a', 'Långsamkokt kycklinggryta med kokosmjölk'),
        _o('b', 'Ugnsbakade rotfrukter med timjan'),
        _o('c', 'Pasta'),
      ],
      mark: ShoppingRowPantryMark.checkDate,
      note: 'Ekologisk',
    );

    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets('360 px, text x$scale, ${dark ? 'dark' : 'light'}', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(360, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 900),
                textScaler: TextScaler.linear(scale),
              ),
              child: MaterialApp(
                locale: const Locale('sv'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
                home: Scaffold(
                  body: ShoppingItemTile(
                    item: long,
                    isCompleted: false,
                    onItemTap: (_) {},
                    onEditItem: (_) {},
                    onDeleteItem: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            Theme.of(tester.element(find.byType(ShoppingRow))).brightness,
            dark ? Brightness.dark : Brightness.light,
          );
          expect(tester.takeException(), isNull);
          expect(find.textContaining('Kolla datum'), findsOneWidget);
        });
      }
    }
  });

  group('buy later (BUT-2545)', () {
    // Monday of 2026-W53.
    final monday = Clock.fixed(DateTime(2026, 12, 28));
    const later = 'Köp senare, till lördag';

    UnifiedShoppingItem salmon({
      DayOfWeek day = DayOfWeek.sat,
      bool bought = false,
      String? insteadOf,
      ShoppingRowPantryMark? mark,
    }) => UnifiedShoppingItem(
      id: 'i1',
      name: 'Laxfilé',
      amount: 600,
      unit: 'g',
      category: 'Kött & fisk',
      bought: bought,
      pantryMark: mark,
      origins: ShoppingItemOrigins.of([
        _o('a', 'Ugnsbakad lax', day: day, insteadOf: insteadOf),
      ]),
    );

    testWidgets('the badge has no glyph, and a screen reader hears it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await withClock(
        monday,
        () => pump(tester, salmon(), week: '2026-W53'),
      );
      expect(find.text(later), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(later)), findsOneWidget);
      final row3 = find.ancestor(
        of: find.text(later),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: row3.first, matching: find.byType(ButleryIcon)),
        findsNothing,
      );
      handle.dispose();
    });

    testWidgets('a week away is named with its date', (tester) async {
      await withClock(
        Clock.fixed(DateTime(2026, 12, 26)),
        () => pump(tester, salmon(), week: '2026-W53'),
      );
      expect(find.text('Köp senare, till lör 2 jan'), findsOneWidget);
    });

    testWidgets('gives way to the swap and the date mark', (tester) async {
      await withClock(
        monday,
        () => pump(tester, salmon(insteadOf: 'torsk'), week: '2026-W53'),
      );
      expect(find.text(later), findsNothing);
      await withClock(
        monday,
        () => pump(
          tester,
          salmon(mark: ShoppingRowPantryMark.checkDate),
          week: '2026-W53',
        ),
      );
      expect(find.text(later), findsNothing);
      expect(find.text('Kolla datum'), findsOneWidget);
    });

    testWidgets('no badge on a bought row or a list without a week', (
      tester,
    ) async {
      await withClock(
        monday,
        () => pump(tester, salmon(bought: true), week: '2026-W53'),
      );
      expect(find.textContaining('Köp senare'), findsNothing);
      await withClock(monday, () => pump(tester, salmon()));
      expect(find.textContaining('Köp senare'), findsNothing);
    });

    testWidgets('the sheet says how long and from when', (tester) async {
      await withClock(monday, () async {
        await pump(
          tester,
          salmon(),
          week: '2026-W53',
          width: 320,
          textScale: 2,
        );
        await tester.tap(find.byKey(ShoppingRow.detailsTapKey));
        await tester.pumpAndSettle();
      });
      expect(
        find.textContaining(
          RegExp(r'^Håller ungefär \d dagar i kylen\. Köp på '),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('eller köp nu och frys in'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
