// Intention: "Fasta dagar" shows the saved rules as a table of days and
// meals. A sentence in the field fills the cells it names, a tapped cell opens
// the sheet that edits, pauses or removes it, all through UserService, in
// light and dark and at 320 and 360 dp with text at 2x.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/messaging/chat_group.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recurring_day_rules/recurring_day_rule_store.dart';
import 'package:butlery/viewmodels/recurring_day_rules_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rule_sheet.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_cell_sheet.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_grid.dart';

import '../../../helpers/user_profile_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _FakeUserService extends MockUserService {
  _FakeUserService(List<RecurringDayRule> rules)
    : profile = testUserProfile().copyWith(recurringDayRules: rules);

  UserProfile profile;
  bool failWrites = false;
  final _listeners = <VoidCallback>{};

  @override
  UserProfile? get currentUserProfile => profile;

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  @override
  Future<bool> setRecurringDayRules(List<RecurringDayRule> rules) async {
    if (failWrites) return false;
    profile = profile.copyWith(recurringDayRules: rules);
    for (final listener in _listeners.toList()) {
      listener();
    }
    return true;
  }
}

class _MockGroups extends Mock implements ChatGroupRepository {}

class _MockPermission extends Mock implements PermissionService {}

ChatGroup _group(List<RecurringDayRule> rules) => ChatGroup(
  id: 'cg1',
  name: 'Familjen',
  memberIds: const ['admin', 'member'],
  adminIds: const ['admin'],
  memberDisplayNames: const {},
  memberAvatarUrls: const {},
  conversationId: 'c1',
  createdBy: 'admin',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
  recurringDayRules: rules,
);

RecurringDayRule _rule(
  DayOfWeek day,
  String text, {
  MealSlot meal = MealSlot.middag,
  List<String> need = const [],
}) => RecurringDayRule(day: day, meal: meal, text: text, need: need);

void main() {
  final sv = AppLocalizationsSv();
  late _FakeUserService users;

  Future<void> setUpUsers(List<RecurringDayRule> rules) async {
    await GetIt.instance.reset();
    users = _FakeUserService(rules);
    GetIt.instance.registerSingleton<UserService>(users);
    GetIt.instance.registerSingleton<OwnProfileReader>(users);
    GetIt.instance.registerSingleton<OwnProfileEditor>(users);
    SharedPreferences.setMockInitialValues({});
    GetIt.instance.registerSingleton<UsualWeekDays>(
      UsualWeekDays(currentUserId: () => 'me'),
    );
    GetIt.instance.registerSingleton<LexiconProvider>(
      const CodeLexiconProvider(),
    );
    prod.ServiceLocator.initialize(DIContainer());
  }

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    bool dark = false,
    Size size = const Size(600, 1600),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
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
  }

  Finder inputIn(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextField),
  );

  Finder cell(DayOfWeek day, MealSlot meal) => find.byKey(
    ValueKey('fixed-day-cell-${RecurringDayRule.idFor(day, meal)}'),
  );

  group('the table', () {
    final seed = [
      _rule(DayOfWeek.mon, 'fisk'),
      _rule(DayOfWeek.tue, 'vegetarisk snabb'),
    ];

    for (final dark in [false, true]) {
      testWidgets('shows each rule in its cell, as the lexicon writes it '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        await setUpUsers(seed);
        await pump(tester, const RecurringDayRulesView(), dark: dark);

        expect(find.text(sv.recurringRulesTitle), findsWidgets);
        expect(
          find.descendant(
            of: cell(DayOfWeek.mon, MealSlot.middag),
            matching: find.text('Fisk'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cell(DayOfWeek.tue, MealSlot.middag),
            matching: find.text('Vegetariskt, snabbt'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('fixed-day-field')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final width in [320.0, 360.0]) {
      testWidgets('fits $width dp with text at 2x and every cell tappable', (
        tester,
      ) async {
        await setUpUsers([
          _rule(DayOfWeek.mon, 'vegetarisk snabb'),
          _rule(DayOfWeek.wed, 'pasta', meal: MealSlot.lunch),
        ]);
        await pump(
          tester,
          const RecurringDayRulesView(),
          size: Size(width, 2400),
          textScale: 2,
        );
        await tester.scrollUntilVisible(
          cell(DayOfWeek.sun, MealSlot.ovrigt),
          200,
          scrollable: find.byType(Scrollable).first,
        );

        expect(tester.takeException(), isNull);
        final rect = tester.getRect(cell(DayOfWeek.sun, MealSlot.ovrigt));
        expect(rect.right, lessThanOrEqualTo(width));
        expect(rect.height, greaterThanOrEqualTo(48));
      });
    }

    testWidgets('a paused rule says so in its cell', (tester) async {
      await setUpUsers([
        _rule(DayOfWeek.mon, 'fisk').copyWith(paused: true),
      ]);
      await pump(tester, const RecurringDayRulesView());

      expect(
        find.descendant(
          of: cell(DayOfWeek.mon, MealSlot.middag),
          matching: find.text('Fisk · ${sv.recurringRulePausedShort}'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the cell tells a screen reader the action, not the rule', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await setUpUsers([_rule(DayOfWeek.mon, 'fisk')]);
      await pump(tester, const RecurringDayRulesView());

      expect(
        find.bySemanticsLabel(RegExp('Ändra fast dag måndag middag')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Lägg till fast dag tisdag middag')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('the field', () {
    testWidgets('Malins mening fills the cells it names, empties the field '
        'and Ångra puts the earlier list back', (tester) async {
      await setUpUsers([_rule(DayOfWeek.sun, 'soppa')]);
      await pump(tester, const RecurringDayRulesView());

      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-field')),
        'fisk på måndagar, tacos på fredagar',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-save')));
      await tester.pumpAndSettle();

      expect(users.profile.recurringDayRules.map((r) => r.id), [
        '1-middag',
        '5-middag',
        '7-middag',
      ]);
      expect(
        tester.widget<TextField>(inputIn('fixed-day-field')).controller!.text,
        isEmpty,
      );
      expect(find.text(sv.fixedDaysApplied), findsOneWidget);

      await tester.tap(find.text(sv.commonUndo));
      await tester.pumpAndSettle();
      expect(users.profile.recurringDayRules.map((r) => r.id), ['7-middag']);
    });

    testWidgets('a sentence that cannot be checked saves nothing and says '
        'which word', (tester) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());

      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-field')),
        'pistagefritt på fredagar',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-save')));
      await tester.pumpAndSettle();

      expect(users.profile.recurringDayRules, isEmpty);
      expect(
        find.text(sv.fixedDaysErrorAllergen('pistagefritt')),
        findsOneWidget,
      );
    });

    testWidgets('words that fell away are named after the save', (
      tester,
    ) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());

      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-field')),
        'fisk på måndagar, lax',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-save')));
      await tester.pumpAndSettle();

      expect(users.profile.recurringDayRules, hasLength(1));
      expect(find.text(sv.fixedDaysNotUnderstood('lax')), findsOneWidget);
    });

    testWidgets('Spara is off while the field is empty', (tester) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());

      final button = tester.widget<FilledButton>(
        find.descendant(
          of: find.byKey(const ValueKey('fixed-day-save')),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.onPressed, isNull);
    });
  });

  group('the cell sheet', () {
    testWidgets('a tapped empty cell saves its text and closes', (
      tester,
    ) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());

      await tester.tap(cell(DayOfWeek.thu, MealSlot.middag));
      await tester.pumpAndSettle();
      expect(find.text('Fast torsdag · Middag'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-cell-text')),
        'fisk',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-cell-save')));
      await tester.pumpAndSettle();

      expect(users.profile.recurringDayRules.single.id, '4-middag');
      expect(find.text('Fast torsdag · Middag'), findsNothing);
    });

    testWidgets('a refused text stays in the sheet with the reason', (
      tester,
    ) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());

      await tester.tap(cell(DayOfWeek.thu, MealSlot.middag));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-cell-text')),
        'blorp',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-cell-save')));
      await tester.pumpAndSettle();

      expect(find.text(sv.fixedDaysErrorNothing('blorp')), findsOneWidget);
      expect(users.profile.recurringDayRules, isEmpty);
    });

    testWidgets('pause keeps the rule, Ta bort removes it and Ångra puts it '
        'back', (tester) async {
      await setUpUsers([_rule(DayOfWeek.mon, 'fisk')]);
      await pump(tester, const RecurringDayRulesView());

      await tester.tap(cell(DayOfWeek.mon, MealSlot.middag));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fixed-day-pause')));
      await tester.pumpAndSettle();
      expect(users.profile.recurringDayRules.single.paused, isTrue);

      await tester.tap(cell(DayOfWeek.mon, MealSlot.middag));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fixed-day-delete')));
      await tester.pumpAndSettle();
      expect(users.profile.recurringDayRules, isEmpty);
      expect(find.text(sv.recurringRuleDeleted), findsOneWidget);

      await tester.tap(find.text(sv.commonUndo));
      await tester.pumpAndSettle();
      expect(users.profile.recurringDayRules, hasLength(1));
    });

    testWidgets('a failed write is said, not swallowed', (tester) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());
      users.failWrites = true;

      await tester.tap(cell(DayOfWeek.thu, MealSlot.middag));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-cell-text')),
        'fisk',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-cell-save')));
      await tester.pumpAndSettle();

      expect(find.text(sv.recurringRuleSaveFailed), findsOneWidget);
    });

    for (final width in [320.0, 360.0]) {
      testWidgets('fits $width dp with text at 2x', (tester) async {
        await setUpUsers([_rule(DayOfWeek.mon, 'fisk')]);
        await pump(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showFixedDayCellSheet(
                context,
                viewModel: RecurringDayRulesViewModel(
                  reader: users,
                  editor: users,
                ),
                day: DayOfWeek.mon,
              ),
              child: const Text('open'),
            ),
          ),
          size: Size(width, 1200),
          textScale: 2,
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('fixed-day-cell-save')),
          findsOneWidget,
        );
      });
    }
  });

  group('the day sheet', () {
    testWidgets('names the day, asks the meal with middag chosen and saves', (
      tester,
    ) async {
      await setUpUsers(const []);
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showRecurringDayRuleSheet(context, DayOfWeek.thu),
            child: const Text('open'),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Fast torsdag · Middag'), findsOneWidget);
      final dinner = tester.widget<FilterChip>(
        find.descendant(
          of: find.byKey(const ValueKey('fixed-day-meal-middag')),
          matching: find.byType(FilterChip),
        ),
      );
      expect(dinner.selected, isTrue);

      await tester.tap(find.byKey(const ValueKey('fixed-day-meal-lunch')));
      await tester.pumpAndSettle();
      expect(find.text('Fast torsdag · Lunch'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('fixed-day-cell-text')),
        'soppa',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fixed-day-cell-save')));
      await tester.pumpAndSettle();

      expect(users.profile.recurringDayRules.single.id, '4-lunch');
    });
  });

  group('the usual week (meny-inkop 3d)', () {
    for (final dark in [false, true]) {
      testWidgets('sits above the field, every middag day ticked at first '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        await setUpUsers([_rule(DayOfWeek.mon, 'fisk')]);
        await pump(tester, const RecurringDayRulesView(), dark: dark);

        expect(find.text(sv.usualWeekIntro), findsOneWidget);
        for (final day in DayOfWeek.values) {
          final chip = tester.widget<ButleryFilterChip>(
            find.byKey(ValueKey('dinner-day-${day.name}')),
          );
          expect(chip.selected, isTrue, reason: day.name);
        }
        expect(
          tester
              .getTopLeft(find.text(sv.usualWeekDinnerTitle.toUpperCase()))
              .dy,
          lessThan(
            tester.getTopLeft(find.byKey(const ValueKey('fixed-day-field'))).dy,
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a tapped day is kept for the account', (tester) async {
      await setUpUsers(const []);
      await pump(tester, const RecurringDayRulesView());

      await tester.tap(find.byKey(const ValueKey('dinner-day-fri')));
      await tester.pumpAndSettle();

      expect(
        await const LunchboxDaysStore().readDinnerDays('me'),
        DayOfWeek.values.toSet()..remove(DayOfWeek.fri),
      );
    });
  });

  group('a group\'s rules', () {
    late _MockGroups groups;
    final seed = [
      _rule(
        DayOfWeek.fri,
        'Fisk, anpassad kost',
        need: const ['nötter'],
      ),
      _rule(DayOfWeek.sun, 'soppa').copyWith(paused: true),
    ];

    Future<void> setUpGroup(String uid) async {
      await setUpUsers(const []);
      groups = _MockGroups();
      when(
        () => groups.watchGroup('cg1'),
      ).thenAnswer((_) => const Stream<ChatGroup?>.empty());
      when(
        () => groups.setRecurringDayRules(any(), any()),
      ).thenAnswer((_) async {});
      final permission = _MockPermission();
      when(() => permission.currentUserId).thenReturn(uid);
      GetIt.instance.registerSingleton<ChatGroupRepository>(groups);
      GetIt.instance.registerSingleton<PermissionService>(permission);
      prod.ServiceLocator.initialize(DIContainer());
    }

    RecurringDayRulesView listFor() => RecurringDayRulesView(
      scope: RecurringRuleScope.group(
        chatGroupId: 'cg1',
        groupName: 'Familjen',
        group: _group(seed),
      ),
    );

    setUpAll(() => registerFallbackValue(<RecurringDayRule>[]));

    for (final dark in [false, true]) {
      testWidgets('a member reads the table: no plus, no field, no sheet, '
          'and an allergen shows only "Anpassad kost" '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        await setUpGroup('member');
        await pump(tester, listFor(), dark: dark);

        expect(
          find.text(sv.recurringRulesGroupTitle('Familjen')),
          findsWidgets,
        );
        expect(find.text('Fisk, anpassad kost'), findsOneWidget);
        expect(find.textContaining('nötter'), findsNothing);
        expect(find.textContaining('Soppa'), findsOneWidget);
        expect(find.byKey(const ValueKey('fixed-day-field')), findsNothing);
        expect(
          find.descendant(
            of: find.byType(FixedDayGrid),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
        expect(find.text(sv.recurringRulesGroupMemberInfo), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final uid in ['admin', 'member']) {
      testWidgets('a group\'s list shows no usual-week day buttons to the '
          '$uid, since those days live on the device (V-73)', (tester) async {
        await setUpGroup(uid);
        await pump(tester, listFor());

        // Positive control: the group table itself is on screen.
        expect(find.text('Fisk, anpassad kost'), findsOneWidget);
        expect(find.byKey(const ValueKey('usual-week-dinner')), findsNothing);
        expect(find.byKey(const ValueKey('usual-week-lunchbox')), findsNothing);
        for (final day in DayOfWeek.values) {
          expect(find.byKey(ValueKey('dinner-day-${day.name}')), findsNothing);
        }
        expect(find.text(sv.usualWeekIntro), findsNothing);
      });
    }

    testWidgets('an admin gets the field and the cells', (tester) async {
      await setUpGroup('admin');
      await pump(tester, listFor());

      expect(find.byKey(const ValueKey('fixed-day-field')), findsOneWidget);
      expect(find.text(sv.fixedDaysIntroGroup), findsOneWidget);
      expect(find.text(sv.recurringRulesGroupMemberInfo), findsNothing);
    });

    testWidgets('a pause saves through the callable, not the profile', (
      tester,
    ) async {
      await setUpGroup('admin');
      await pump(tester, listFor());

      await tester.tap(cell(DayOfWeek.fri, MealSlot.middag));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fixed-day-pause')));
      await tester.pumpAndSettle();

      final captured =
          verify(
                () => groups.setRecurringDayRules('cg1', captureAny()),
              ).captured.single
              as List<RecurringDayRule>;
      expect(captured.first.paused, isTrue);
      expect(captured.first.need, ['nötter']);
      expect(users.profile.recurringDayRules, isEmpty);
    });

    testWidgets('the sheet shows the picked allergen as a chip, and the '
        'note about members reading it only once one is chosen', (
      tester,
    ) async {
      await setUpGroup('admin');
      await pump(tester, listFor());

      await tester.tap(cell(DayOfWeek.mon, MealSlot.middag));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fixed-day-need-note')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('fixed-day-need-gluten')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fixed-day-need-note')), findsOneWidget);
      expect(find.text(sv.fixedDaysGroupNeedNote), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('fixed-day-cell-save')));
      await tester.pumpAndSettle();

      final captured =
          verify(
                () => groups.setRecurringDayRules('cg1', captureAny()),
              ).captured.single
              as List<RecurringDayRule>;
      final saved = captured.firstWhere((r) => r.id == '1-middag');
      expect(saved.need, ['gluten']);
      expect(saved.text, 'Anpassad kost');
    });

    testWidgets('editing a group cell shows its need ticked and the phrase '
        'out of the text', (tester) async {
      await setUpGroup('admin');
      await pump(tester, listFor());

      await tester.tap(cell(DayOfWeek.fri, MealSlot.middag));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(inputIn('fixed-day-cell-text'))
            .controller!
            .text,
        'Fisk',
      );
      expect(
        tester
            .widget<FilterChip>(
              find.descendant(
                of: find.byKey(const ValueKey('fixed-day-need-nötter')),
                matching: find.byType(FilterChip),
              ),
            )
            .selected,
        isTrue,
      );
    });
  });
}
