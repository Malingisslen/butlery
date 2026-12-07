/// The shared week picture, drawn under a light and under a dark app against
/// ONE file: both passing is the proof that the picture is always light.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/week_share_image.dart';

import '../../widget/golden/golden_helper.dart'
    show installGoldenImageErrorFilter;
import 'linux_golden_helper.dart';

const _file = 'goldens/veckobild.png';
const _boundary = ValueKey('week-share-image-boundary');

WeekShareImageData _week() {
  final monday = DateTime(2026, 12, 7);
  WeeklyMenuPlanEntry entry(DayOfWeek d, MealSlot s, String t) =>
      WeeklyMenuPlanEntry(
        id: '$d-$s-$t',
        day: d,
        slot: s,
        recipeId: t,
        recipeTitle: t,
      );
  final plan = WeeklyMenuPlan(
    id: 'w',
    userId: 'u',
    weekStartDate: monday,
    entries: [
      entry(DayOfWeek.mon, MealSlot.middag, 'Laxpasta med citron och dill'),
      entry(DayOfWeek.mon, MealSlot.lunch, 'Linsgryta'),
      entry(DayOfWeek.thu, MealSlot.middag, 'Tacos'),
      entry(DayOfWeek.thu, MealSlot.lunch, 'Tacos'),
      entry(DayOfWeek.thu, MealSlot.ovrigt, 'Kanelbullar'),
      entry(
        DayOfWeek.fri,
        MealSlot.middag,
        'Långkokt revbensspjäll med rostade rotfrukter, tryffelmos och '
        'rödvinssky enligt mormors gamla recept',
      ),
      entry(DayOfWeek.sat, MealSlot.lunch, 'Smörgåstårta'),
    ],
    createdAt: monday,
    updatedAt: monday,
    lunchboxes: const {
      (day: DayOfWeek.tue, slot: MealSlot.middag): Lunchbox(
        source: LunchboxSource.leftovers,
      ),
    },
  );
  return WeekShareImageData.fromPlan(
    plan,
    monday,
    entryTitle: (e) => e.recipeTitle,
    boxTitle: (day, slot) => day == DayOfWeek.tue && slot == MealSlot.middag
        ? 'Köttbullar med potatismos'
        : null,
  );
}

void main() {
  refuseUpdateOffLinux();

  setUpAll(loadGoldenFonts);

  for (final dark in [false, true]) {
    final name = dark ? 'dark app' : 'light app';
    testWidgets(
      'the week picture under a $name',
      (tester) async {
        tester.view.physicalSize = Size(
          kWeekShareImageSize.width * kWeekShareImagePixelRatio,
          kWeekShareImageSize.height * kWeekShareImagePixelRatio,
        );
        tester.view.devicePixelRatio = kWeekShareImagePixelRatio;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('sv'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            home: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: _boundary,
                child: WeekShareImage(_week()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final outer = FlutterError.onError;
        final errors = <FlutterErrorDetails>[];
        FlutterError.onError = errors.add;
        installGoldenImageErrorFilter();
        try {
          await expectLater(
            find.byKey(_boundary),
            matchesGoldenFile(_file),
          );
        } finally {
          FlutterError.onError = outer;
        }
        if (errors.isNotEmpty) {
          fail(errors.map((e) => e.exceptionAsString()).join('\n\n'));
        }
      },
      skip: !linuxGoldensCompareHere,
    );
  }
}
