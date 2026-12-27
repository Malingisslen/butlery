/// The week as an A4 picture: what it says, what it never says, and that it
/// holds its shape under long names, large text and a dark app.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/brand/butlery_cloche.dart';
import 'package:butlery/widgets/common/brand/butlery_lockup.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/menu/week_share_image.dart';

final _monday = DateTime(2026, 12, 7);

WeeklyMenuPlanEntry _entry(
  DayOfWeek day,
  MealSlot slot,
  String title, {
  String? proposedBy,
  List<String> votedInBy = const [],
}) => WeeklyMenuPlanEntry(
  id: '$day-$slot-$title',
  day: day,
  slot: slot,
  recipeId: 'r-$title',
  recipeTitle: title,
  proposedBy: proposedBy,
  votedInBy: votedInBy,
);

WeeklyMenuPlan _plan(
  List<WeeklyMenuPlanEntry> entries, {
  Map<BoxSlot, Lunchbox> boxes = const {},
  Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
  Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
}) => WeeklyMenuPlan(
  id: 'w',
  userId: 'u',
  weekStartDate: _monday,
  entries: entries,
  createdAt: _monday,
  updatedAt: _monday,
  lunchboxes: boxes,
  eaterCounts: eaterCounts,
  presenceBySlot: presence,
);

WeekShareImageData _data(
  WeeklyMenuPlan plan, {
  Map<BoxSlot, String> boxTitles = const {},
  String Function(WeeklyMenuPlanEntry)? entryTitle,
}) => WeekShareImageData.fromPlan(
  plan,
  _monday,
  entryTitle: entryTitle ?? (e) => e.recipeTitle,
  boxTitle: (day, slot) => boxTitles[(day: day, slot: slot)],
);

Future<void> _pump(
  WidgetTester tester,
  WeekShareImageData data, {
  double textScale = 1,
  bool dark = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          textScaler: TextScaler.linear(textScale),
          platformBrightness: dark ? Brightness.dark : Brightness.light,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: WeekShareImage(data, key: const ValueKey('page')),
        ),
      ),
    ),
  );
}

void main() {
  test('a party\'s other dishes stand under the dinner, not as övrigt', () {
    final plan = _plan([
      _entry(DayOfWeek.sat, MealSlot.middag, 'Stek'),
      _entry(DayOfWeek.sat, MealSlot.ovrigt, 'Soppa').withCourse(
        PartyCourse.starter,
      ),
    ]).copyWith(parties: {DayOfWeek.sat: const <String>{}});

    final sat = WeekShareImageData.fromPlan(
      plan,
      _monday,
      entryTitle: (e) => e.recipeTitle,
      boxTitle: (_, _) => null,
      showParty: true,
    ).days[DayOfWeek.sat.index];

    expect(sat.courses, [(course: PartyCourse.starter, title: 'Soppa')]);
    expect(sat.other, isEmpty);
    expect(_data(plan).days[DayOfWeek.sat.index].other, ['Soppa']);
  });

  test('an evening of leftovers is on the picture as that day\'s middag '
      '(BUT-2540)', () {
    const at = (day: DayOfWeek.wed, slot: MealSlot.middag);
    final data = _data(
      _plan(
        [_entry(DayOfWeek.mon, MealSlot.middag, 'Linsgryta')],
        boxes: {
          at: const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.mon,
            portions: 2,
            dinner: LeftoverDinner.suggested,
          ),
        },
      ),
      boxTitles: {at: 'Linsgryta'},
    );

    final wednesday = data.days[DayOfWeek.wed.index];
    expect(wednesday.dinner, 'Linsgryta');
    expect(wednesday.dinnerFromBox, isTrue);
  });

  final fullWeek = _plan([
    _entry(DayOfWeek.mon, MealSlot.middag, 'Laxpasta'),
    _entry(DayOfWeek.mon, MealSlot.lunch, 'Linsgryta'),
    _entry(DayOfWeek.wed, MealSlot.lunch, 'Soppa'),
    _entry(DayOfWeek.fri, MealSlot.middag, 'Tacos'),
    _entry(DayOfWeek.fri, MealSlot.ovrigt, 'Kanelbullar'),
  ]);

  testWidgets('heading and seven day rows, Monday to Sunday', (tester) async {
    await _pump(tester, _data(fullWeek));

    expect(find.text('Vecka 50 · 7–13 dec'), findsOneWidget);
    for (final day in [
      'Mån 7',
      'Tis 8',
      'Ons 9',
      'Tors 10',
      'Fre 11',
      'Lör 12',
      'Sön 13',
    ]) {
      expect(find.text(day), findsOneWidget, reason: day);
    }
    expect(find.text('Butlery'), findsOneWidget);
  });

  testWidgets('"Inget planerat" only on fully empty days', (tester) async {
    await _pump(tester, _data(fullWeek));

    // Tuesday, Thursday, Saturday and Sunday are empty; Wednesday has lunch.
    expect(find.text('Inget planerat'), findsNWidgets(4));
    expect(find.text('Lunch: Soppa'), findsOneWidget);
    expect(find.text('Lunch: Linsgryta'), findsOneWidget);
    expect(find.text('Övrigt: Kanelbullar'), findsOneWidget);
  });

  testWidgets('boxes: leftovers dinner, frozen lunch, övrigt line, no dish', (
    tester,
  ) async {
    const box = Lunchbox(source: LunchboxSource.leftovers);
    final plan = _plan(
      [
        _entry(DayOfWeek.sat, MealSlot.ovrigt, 'Bulle'),
        _entry(DayOfWeek.sat, MealSlot.ovrigt, 'Kaka'),
        _entry(DayOfWeek.tue, MealSlot.middag, 'Ignoreras'),
      ],
      boxes: {
        (day: DayOfWeek.mon, slot: MealSlot.middag): box,
        (day: DayOfWeek.tue, slot: MealSlot.middag): box,
        (day: DayOfWeek.wed, slot: MealSlot.lunch): box,
        (day: DayOfWeek.thu, slot: MealSlot.lunch): box,
        (day: DayOfWeek.sat, slot: MealSlot.ovrigt): box,
      },
    );
    await _pump(
      tester,
      _data(
        plan,
        boxTitles: {
          (day: DayOfWeek.mon, slot: MealSlot.middag): 'Köttbullar',
          (day: DayOfWeek.tue, slot: MealSlot.middag): 'Gryta',
          (day: DayOfWeek.wed, slot: MealSlot.lunch): 'Fryst lasagne',
          (day: DayOfWeek.sat, slot: MealSlot.ovrigt): 'Matlåda',
        },
      ),
    );

    expect(find.textContaining('Köttbullar', findRichText: true), findsOne);
    expect(find.textContaining('rester', findRichText: true), findsWidgets);
    // The box wins over a dish in the same dinner cell.
    expect(find.textContaining('Ignoreras', findRichText: true), findsNothing);
    expect(find.textContaining('Gryta', findRichText: true), findsOneWidget);
    expect(find.text('Lunch: Fryst lasagne'), findsOneWidget);
    expect(find.text('Övrigt: Bulle, Kaka, Matlåda'), findsOneWidget);
    // Thursday's box has no dish: nothing is shown for it.
    expect(find.text('Inget planerat'), findsWidgets);
  });

  testWidgets('names come from entryTitle, not the saved title', (
    tester,
  ) async {
    final plan = _plan([
      _entry(DayOfWeek.mon, MealSlot.middag, 'Gammalt namn'),
    ]);
    await _pump(tester, _data(plan, entryTitle: (_) => 'Nytt namn'));

    expect(find.textContaining('Nytt namn', findRichText: true), findsOne);
    expect(find.textContaining('Gammalt', findRichText: true), findsNothing);
  });

  testWidgets('no names of people, headcount, brand marks or icons', (
    tester,
  ) async {
    final plan = _plan(
      [
        _entry(
          DayOfWeek.mon,
          MealSlot.middag,
          'Pasta',
          proposedBy: 'uid-anna',
          votedInBy: const ['uid-anna', 'uid-bo'],
        ),
      ],
      boxes: {
        (day: DayOfWeek.tue, slot: MealSlot.lunch): const Lunchbox(
          source: LunchboxSource.leftovers,
          takerIds: ['uid-anna'],
        ),
      },
      eaterCounts: {
        DayOfWeek.mon: {MealSlot.middag: 5},
      },
      presence: {
        DayOfWeek.mon: {
          MealSlot.middag: ['uid-anna'],
        },
      },
    );
    await _pump(
      tester,
      _data(plan, boxTitles: {(day: DayOfWeek.tue, slot: MealSlot.lunch): 'X'}),
    );

    expect(find.textContaining('Anna'), findsNothing);
    expect(find.textContaining('uid-'), findsNothing);
    expect(find.textContaining('äter'), findsNothing);
    expect(find.textContaining(RegExp(r'(^|\D)5(\D|$)')), findsNothing);
    expect(find.byType(ButleryCloche), findsNothing);
    expect(find.byType(ButleryLockup), findsNothing);
    expect(find.byType(ButleryIcon), findsNothing);
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('120-character names on every day stay on the page', (
    tester,
  ) async {
    final long = List.filled(12, 'Långnamnsgryta').join(' ').substring(0, 120);
    final entries = [
      for (final d in DayOfWeek.values) ...[
        _entry(d, MealSlot.middag, '$long ${d.name}'),
        _entry(d, MealSlot.lunch, '$long ${d.name}'),
        _entry(d, MealSlot.ovrigt, '$long ${d.name}'),
        _entry(d, MealSlot.ovrigt, '$long ${d.name} två'),
      ],
    ];
    await _pump(tester, _data(_plan(entries)));

    expect(tester.takeException(), isNull);
    final page = tester.getRect(find.byKey(const ValueKey('page')));
    expect(page.size, kWeekShareImageSize);
    final mark = tester.getRect(find.text('Butlery'));
    expect(page.contains(mark.topLeft), isTrue);
    expect(page.contains(mark.bottomRight), isTrue);
  });

  testWidgets('2x text size leaves every day row the size it has at 1x', (
    tester,
  ) async {
    final data = _data(fullWeek);
    Future<List<Size>> rows(double scale) async {
      await _pump(tester, data, textScale: scale);
      return [
        for (final t in [
          'Mån 7',
          'Tis 8',
          'Ons 9',
          'Tors 10',
          'Fre 11',
          'Lör 12',
          'Sön 13',
        ])
          tester.getSize(find.text(t)),
      ];
    }

    final one = await rows(1);
    final two = await rows(2);
    expect(two, one);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dark app still gets a light page', (tester) async {
    await _pump(tester, _data(fullWeek), dark: true);

    final light = AppTheme.lightTheme.colorScheme;
    final page = find.byKey(const ValueKey('page'));
    final fill = tester.widget<Material>(
      find.descendant(of: page, matching: find.byType(Material)).first,
    );
    expect(fill.color, light.surface);
    final title = tester.widget<Text>(find.text('Vecka 50 · 7–13 dec'));
    expect(title.style!.color, light.onSurface);
  });
}
