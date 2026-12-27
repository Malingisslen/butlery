/// BUT-2539: "Fasta dagar" with one and two usual weeks, their sheets and the
/// row in an empty week, on a 360 dp phone.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_row.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_weeks_sheets.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/user_profile_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../widget/widgets/menu/usual_weeks_harness.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _Shot {
  const _Shot(
    this.name, {
    this.two = true,
    this.three = false,
    this.open,
    this.row = false,
    this.height = 800,
  });

  final String name;

  /// Two usual weeks, else none saved.
  final bool two;

  /// A third week, chosen by hand.
  final bool three;

  /// Opens a sheet over an empty page.
  final Future<void> Function(BuildContext context, UsualHarness h)? open;

  /// The row of an empty week instead of "Fasta dagar".
  final bool row;
  final double height;
}

Future<void> _weekSheet(BuildContext context, UsualHarness h) =>
    showUsualWeekSheet(context, _viewModel(h), 'b', boxes: true);

final _shots = <_Shot>[
  const _Shot('usual_fasta_en_vecka', two: false, height: 1300),
  const _Shot('usual_fasta_tva_veckor', height: 1100),
  const _Shot('usual_ark_vecka', open: _weekSheet),
  _Shot(
    'usual_ark_tva_veckor',
    two: false,
    open: (context, h) =>
        showNewUsualWeeksSheets(context, _viewModel(h), boxes: true),
  ),
  _Shot(
    'usual_ark_vilken_vecka',
    three: true,
    open: (context, h) =>
        showPickUsualWeekSheet(context, _viewModel(h), usualNow),
  ),
  _Shot(
    'usual_ark_byter',
    open: (context, h) => showUsualWeekChangeSheet(context, _viewModel(h)),
  ),
  const _Shot('usual_rad_tom_vecka', row: true, height: 180),
];

/// The view model resolves everything through the locator, as in the app, and
/// its roster is read before a sheet asks for it.
final _viewModels = Expando<Object>();
dynamic _viewModel(UsualHarness h) => _viewModels[h]!;

Future<UsualHarness> _start(WidgetTester tester, _Shot shot) async {
  final h = await UsualHarness.start(
    tester,
    shared: shot.three
        ? usualPair().withWeek(usualWeek('c', 'Semestervecka'))
        : shot.two
        ? usualPair()
        : null,
  );
  final flags = _MockFlags();
  when(() => flags.isEnabled(any())).thenReturn(false);
  for (final on in const [
    FeatureFlags.enableUsualWeeks,
    FeatureFlags.enableMealBoxes,
    FeatureFlags.enableLeftoverDinners,
  ]) {
    when(() => flags.isEnabled(on)).thenReturn(true);
  }
  TestServiceLocator.registerMock<FeatureFlagService>(flags);
  final users = MockUserService();
  when(() => users.currentUserProfile).thenReturn(UserProfileFactory.build());
  TestServiceLocator.registerMock<UserService>(users);
  TestServiceLocator.registerMock<OwnProfileReader>(users);
  TestServiceLocator.registerMock<OwnProfileEditor>(users);
  TestServiceLocator.registerMock<LexiconProvider>(const CodeLexiconProvider());
  TestServiceLocator.registerMock<UsualWeeksService>(h.service);
  TestServiceLocator.registerMock<HouseholdRosterService>(h.rosters);
  TestServiceLocator.registerMock<OwnHouseholds>(h.households);
  TestServiceLocator.registerMock<UsualWeekDays>(h.days);
  return h;
}

void main() {
  setUpAll(loadGoldenFonts);

  late StateEnvironment environment;
  setUp(() async => environment = await StateEnvironment.setUp(online: true));
  tearDown(() => environment.tearDown());

  void picture(
    _Shot shot,
    Brightness mode, {
    String suffix = '',
    double textScale = 1,
    Locale locale = const Locale('sv'),
  }) {
    final file = '${shot.name}${suffix}_${mode.name}';
    testWidgets(
      file,
      (tester) async {
        setStateSurface(tester, size: Size(360, shot.height * textScale));
        await withClock(Clock.fixed(usualNow), () async {
          final h = await _start(tester, shot);
          final vm = h.viewModel();
          _viewModels[h] = vm;
          await tester.pump();

          late BuildContext page;
          final home = shot.row
              // Under "Börja från en sparad vecka", as in the week menu.
              ? Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(AppDimensions.space16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppDimensions.space12,
                      children: [
                        Builder(
                          builder: (context) => ButleryListRow(
                            label: AppLocalizations.of(
                              context,
                            ).menuSavedWeeksRow,
                            leading: ButleryIcons.folder,
                            onTap: () {},
                          ),
                        ),
                        UsualWeekRow(weekStart: DateTime(2026, 3, 9)),
                      ],
                    ),
                  ),
                )
              : shot.open == null
              ? const RecurringDayRulesView()
              : Scaffold(
                  body: Builder(
                    builder: (context) {
                      page = context;
                      return const SizedBox.expand();
                    },
                  ),
                );
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: themeFor(mode),
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: home,
            ),
          );
          await tester.pumpAndSettle();
          if (shot.open case final open?) {
            unawaited(open(page, h));
            await tester.pumpAndSettle();
          }
          await expectScreenGolden('goldens/$file.png');
        });
      },
      // Compared where it was made, pumped everywhere with the smoke flag.
      skip: !linuxGoldensCompareHere && !goldenSmokeRun,
    );
  }

  for (final shot in _shots) {
    for (final mode in Brightness.values) {
      picture(shot, mode);
    }
  }
  for (final shot in _shots) {
    if (const [
      'usual_fasta_tva_veckor',
      'usual_ark_vecka',
      'usual_rad_tom_vecka',
    ].contains(shot.name)) {
      picture(shot, Brightness.light, suffix: '_200', textScale: 2);
    }
    if (shot.name == 'usual_fasta_tva_veckor') {
      picture(
        shot,
        Brightness.light,
        suffix: '_en',
        locale: const Locale('en'),
      );
    }
  }
}
