// Intention: the allergens page saves every choice at once and offers no Spara;
// removal asks first; the tabs and groups leave every allergen and diet
// reachable, the summary names whatever is tracked, and the label note and
// disclaimer stay in view on each tab. Drives the real view over a mocked
// UserService.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/user_service/own_allergen_list_base.dart';
import 'package:butlery/widgets/common/list/butlery_checkbox_grid.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/settings/allergen_preferences_view.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';

import '../infrastructure/helpers/own_preferences_stub.dart';
import '../infrastructure/mocks/production_mocks.dart';

final _seedPrefs = const UserAllergenPreferences(
  trackedAllergens: {'gluten', 'mjölk'},
  trackedDietary: {'vegansk'},
  showOnDetail: true,
  showCoverage: true,
).withOwnConsent(DateTime.utc(2026, 10, 1));

void main() {
  final sv = AppLocalizationsSv();
  late MockUserService userService;

  setUp(() async {
    await GetIt.instance.reset();
    registerFallbackValue(UserAllergenPreferences.defaults);
    registerFallbackValue(OwnAllergenListBase(UserAllergenPreferences.none));
    userService = MockUserService();
    stubOwnPreferences(userService, _seedPrefs);
    when(
      () => userService.updateAllergenPreferences(
        any(),
        builtOn: any(named: 'builtOn'),
      ),
    ).thenAnswer((_) async => true);
    GetIt.instance.registerSingleton<UserService>(userService);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pumpView(WidgetTester tester, {String? backTo}) async {
    tester.view.physicalSize = const Size(600, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      original?.call(details);
    };
    addTearDown(() => FlutterError.onError = original);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: AllergenPreferencesView(backTo: backTo),
      ),
    );
    await tester.pumpAndSettle();
  }

  UserAllergenPreferences lastSaved() =>
      verify(
            () => userService.updateAllergenPreferences(
              captureAny(),
              builtOn: any(named: 'builtOn'),
            ),
          ).captured.last
          as UserAllergenPreferences;

  testWidgets('the page is named as its Mer row and has no Spara', (
    tester,
  ) async {
    await pumpView(tester);

    expect(find.text(sv.moreAllergens), findsWidgets);
    expect(find.text(sv.commonSave), findsNothing);
    expect(find.text(sv.allergenSaveSettings), findsNothing);
  });

  testWidgets('Back is named after where the caller says it leads', (
    tester,
  ) async {
    await pumpView(tester, backTo: sv.moreTitle);
    expect(
      tester.widget<ButleryTopBar>(find.byType(ButleryTopBar)).backTo,
      'Mer',
    );
  });

  // The banners and empty states that also open this page lead elsewhere.
  testWidgets('opened without a destination, Back names none', (
    tester,
  ) async {
    await pumpView(tester);
    expect(
      tester.widget<ButleryTopBar>(find.byType(ButleryTopBar)).backTo,
      isNull,
    );
  });

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is UnderlineTabs),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder gridCell(String label) => find.descendant(
    of: find.byType(ButleryCheckboxGrid),
    matching: find.text(label),
  );

  String summaryText(WidgetTester tester) => tester
      .widgetList<RichText>(
        find.descendant(
          of: find.byType(AllergenSummary),
          matching: find.byType(RichText),
        ),
      )
      .map((t) => t.text.toPlainText())
      .join('\n');

  testWidgets('every allergen is a cell on Allergener and every diet a cell '
      'on Specialkost', (tester) async {
    await pumpView(tester);

    for (final label in AllergenPreferenceOptions.allergens.values) {
      expect(gridCell(label), findsOneWidget, reason: label);
    }

    await openTab(tester, sv.allergenSectionDietary);
    for (final label in AllergenPreferenceOptions.dietary.values) {
      expect(gridCell(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('the allergens are drawn under their group headings', (
    tester,
  ) async {
    await pumpView(tester);

    for (final group in AllergenGroup.values) {
      final heading = find.text(group.title(sv).toUpperCase());
      expect(heading, findsOneWidget, reason: group.name);
      final section = find.ancestor(
        of: heading,
        matching: find.byType(ButleryListSection),
      );
      for (final key in group.keys) {
        expect(
          find.descendant(
            of: section,
            matching: find.text(AllergenPreferenceOptions.allergens[key]!),
          ),
          findsOneWidget,
          reason: '$key under ${group.name}',
        );
      }
    }
  });

  testWidgets('the retag action is an outlined button on Visning, above the '
      'maintenance rows', (tester) async {
    await pumpView(tester);
    final retag = find.widgetWithText(
      OutlinedButton,
      AppLocalizationsSv().allergenRetagRow,
    );
    expect(retag, findsNothing);
    expect(find.text(sv.ownAllergenRemoveRow), findsNothing);

    await openTab(tester, sv.allergenTabDisplay);
    await tester.ensureVisible(retag);
    expect(retag, findsOneWidget);
    expect(
      tester.getTopLeft(retag).dy,
      lessThan(tester.getTopLeft(find.text(sv.ownAllergenRemoveRow)).dy),
    );
  });

  testWidgets('a choice made on Allergener survives a visit to the other '
      'tabs and is saved', (tester) async {
    await pumpView(tester);
    final egg = AllergenPreferenceOptions.allergens['ägg']!;

    await tester.tap(gridCell(egg));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(lastSaved().trackedAllergens, contains('ägg'));

    await openTab(tester, sv.allergenSectionDietary);
    expect(summaryText(tester), contains('ägg'));
    await openTab(tester, sv.allergenTabDisplay);
    await openTab(tester, sv.allergenSectionAllergens);

    final grid = tester.widget<ButleryCheckboxGrid>(
      find.ancestor(
        of: gridCell(egg),
        matching: find.byType(ButleryCheckboxGrid),
      ),
    );
    expect(grid.isSelected('ägg'), isTrue);
    expect(grid.isSelected('laktos'), isFalse);
    expect(gridCell(egg), findsOneWidget);
    expect(summaryText(tester), contains('ägg'));
  });

  testWidgets('the summary names each chosen allergen and diet on every tab, '
      'a stored key outside the option list included', (tester) async {
    stubOwnPreferences(
      userService,
      UserAllergenPreferences(
        trackedAllergens: {
          ...AllergenPreferenceOptions.allergens.keys,
          'okänd-nyckel',
        },
        trackedDietary: AllergenPreferenceOptions.dietary.keys.toSet(),
      ),
    );
    await pumpView(tester);

    for (final tab in [
      sv.allergenSectionAllergens,
      sv.allergenSectionDietary,
      sv.allergenTabDisplay,
    ]) {
      await openTab(tester, tab);
      final lines = summaryText(tester).split('\n');
      expect(lines, hasLength(2));
      expect(lines[0], startsWith(sv.allergenSummaryAllergens));
      expect(lines[1], startsWith(sv.allergenSummaryDietary));
      final allergenWords = lines[0]
          .substring(sv.allergenSummaryAllergens.length)
          .replaceAll('.', '')
          .split(',')
          .map((w) => w.trim().toLowerCase())
          .toSet();
      final dietWords = lines[1]
          .substring(sv.allergenSummaryDietary.length)
          .replaceAll('.', '')
          .split(',')
          .map((w) => w.trim().toLowerCase())
          .toSet();
      for (final label in AllergenPreferenceOptions.allergens.values) {
        expect(allergenWords, contains(label.toLowerCase()), reason: label);
      }
      expect(allergenWords, contains('okänd-nyckel'));
      for (final label in AllergenPreferenceOptions.dietary.values) {
        expect(dietWords, contains(label.toLowerCase()), reason: label);
      }
    }
  });

  testWidgets('with nothing chosen the summary says so', (tester) async {
    stubOwnPreferences(userService, UserAllergenPreferences.none);
    await pumpView(tester);

    expect(
      summaryText(tester),
      '${sv.allergenSummaryAllergens} ${sv.allergenSummaryNone}.\n'
      '${sv.allergenSummaryDietary} ${sv.allergenSummaryNone}.',
    );
  });

  testWidgets('the summary lowers the labels it lists', (
    tester,
  ) async {
    stubOwnPreferences(
      userService,
      const UserAllergenPreferences(
        trackedAllergens: {'gluten', 'mjölk'},
        trackedDietary: {'vegansk'},
      ),
    );
    await pumpView(tester);

    expect(
      summaryText(tester),
      '${sv.allergenSummaryAllergens} gluten, mjölk.\n'
      '${sv.allergenSummaryDietary} vegansk.',
    );
  });

  testWidgets('the label note and the disclaimer are on every tab and say '
      'that usually free is shown as free', (tester) async {
    expect(
      sv.allergenLabelNote,
      'Märkningen bygger på ingredienslistan och på vad varor vanligen '
      'innehåller. Läs alltid förpackningen.',
    );
    expect(
      sv.allergenDisclaimer,
      'Bedömningen är automatisk och vägledande. Varor som vanligen är fria '
      'från något visas som fria. Läs alltid originalreceptet och '
      'förpackningarna. Ersätter inte medicinsk rådgivning.',
    );
    await pumpView(tester);

    for (final tab in [
      sv.allergenSectionAllergens,
      sv.allergenSectionDietary,
      sv.allergenTabDisplay,
    ]) {
      await openTab(tester, tab);
      expect(find.text(sv.allergenLabelNote), findsOneWidget, reason: tab);
      expect(find.text(sv.allergenDisclaimer), findsOneWidget, reason: tab);
    }
  });

  test('every allergen key sits in exactly one group', () {
    final grouped = [for (final g in AllergenGroup.values) ...g.keys];
    expect(grouped.toSet(), hasLength(grouped.length));
    expect(
      grouped.toSet(),
      AllergenPreferenceOptions.allergens.keys.toSet(),
    );
    final drawn = [for (final g in AllergenGroup.values) ...g.options.keys];
    expect(drawn, hasLength(AllergenPreferenceOptions.allergens.length));
    expect(drawn.toSet(), AllergenPreferenceOptions.allergens.keys.toSet());
  });

  testWidgets('tapping a checkbox saves at once and shows the snackbar', (
    tester,
  ) async {
    await pumpView(tester);

    await tester.tap(
      find.text(AllergenPreferenceOptions.allergens['gluten']!),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(lastSaved().trackedAllergens, isNot(contains('gluten')));
    expect(find.text(sv.allergenSettingsSaved), findsOneWidget);
  });

  testWidgets('flipping a display toggle saves at once', (tester) async {
    await pumpView(tester);
    await openTab(tester, sv.allergenTabDisplay);

    await tester.tap(find.text(sv.allergenDisplayOnDetailTitle));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(lastSaved().showOnDetail, isFalse);
  });

  testWidgets('removing all choices asks first, then withdraws', (
    tester,
  ) async {
    when(userService.withdrawAllergenConsent).thenAnswer((_) async => true);
    await pumpView(tester);
    await openTab(tester, sv.allergenTabDisplay);

    await tester.tap(find.text(sv.ownAllergenRemoveRow));
    await tester.pumpAndSettle();
    expect(find.text(sv.ownAllergenRemoveTitle), findsOneWidget);
    verifyNever(userService.withdrawAllergenConsent);

    await tester.tap(find.text(sv.commonDelete));
    await tester.pumpAndSettle();

    verify(userService.withdrawAllergenConsent).called(1);
    expect(find.text(sv.ownAllergenRemoved), findsOneWidget);
    verifyNever(
      () => userService.updateAllergenPreferences(
        any(),
        builtOn: any(named: 'builtOn'),
      ),
    );
  });

  testWidgets('a failed removal says so, not that the choices are gone', (
    tester,
  ) async {
    when(userService.withdrawAllergenConsent).thenAnswer((_) async => false);
    await pumpView(tester);
    await openTab(tester, sv.allergenTabDisplay);

    await tester.tap(find.text(sv.ownAllergenRemoveRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.commonDelete));
    await tester.pumpAndSettle();

    expect(find.text(sv.ownAllergenRemoved), findsNothing);
    expect(
      find.textContaining(sv.errorCouldNotUpdateAllergenSettings),
      findsOneWidget,
    );
  });

  testWidgets('cancelling the removal keeps the choices', (tester) async {
    await pumpView(tester);
    await openTab(tester, sv.allergenTabDisplay);

    await tester.tap(find.text(sv.ownAllergenRemoveRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();

    verifyNever(userService.withdrawAllergenConsent);
    verifyNever(
      () => userService.updateAllergenPreferences(
        any(),
        builtOn: any(named: 'builtOn'),
      ),
    );
  });

  group('consent before the first stored choice (BUT-2569)', () {
    final egg = AllergenPreferenceOptions.allergens['ägg']!;

    bool eggTicked(WidgetTester tester) => tester
        .widget<ButleryCheckboxGrid>(
          find.ancestor(
            of: gridCell(egg),
            matching: find.byType(ButleryCheckboxGrid),
          ),
        )
        .isSelected('ägg');

    Future<void> tapEgg(WidgetTester tester) async {
      await tester.tap(gridCell(egg));
      await tester.pumpAndSettle();
    }

    testWidgets('the first tick asks, and "Inte nu" leaves it unticked and '
        'saves nothing', (tester) async {
      stubOwnPreferences(userService, UserAllergenPreferences.none);
      await pumpView(tester);

      await tapEgg(tester);
      expect(find.text(sv.ownAllergenConsentTitle), findsOneWidget);
      await tester.tap(find.text(sv.ownAllergenConsentNotNow));
      await tester.pumpAndSettle();

      expect(eggTicked(tester), isFalse);
      verifyNever(
        () => userService.updateAllergenPreferences(
          any(),
          builtOn: any(named: 'builtOn'),
        ),
      );
    });

    testWidgets('agreeing saves the tick with its record, and the next tick '
        'does not ask again', (tester) async {
      stubOwnPreferences(userService, UserAllergenPreferences.none);
      await pumpView(tester);

      await tapEgg(tester);
      await tester.tap(find.text(sv.ownAllergenConsentAgree));
      await tester.pumpAndSettle();

      final saved = lastSaved();
      expect(saved.trackedAllergens, {'ägg'});
      expect(saved.hasOwnConsent, isTrue);
      stubOwnPreferences(userService, saved);

      // What "Innehåller inte" means is told once, after the first allergy.
      expect(find.text(sv.allergenUsuallyRule), findsOneWidget);
      await tester.tap(find.text(sv.allergenUsuallyUnderstood));
      await tester.pumpAndSettle();
      expect(find.text(sv.allergenUsuallyRule), findsNothing);

      await tester.tap(
        gridCell(AllergenPreferenceOptions.allergens['gluten']!),
      );
      await tester.pumpAndSettle();
      expect(find.text(sv.ownAllergenConsentTitle), findsNothing);
      expect(find.text(sv.allergenUsuallyRule), findsNothing);
      expect(lastSaved().trackedAllergens, {'ägg', 'gluten'});
    });

    testWidgets('a first allergy that could not be saved explains nothing', (
      tester,
    ) async {
      stubOwnPreferences(userService, UserAllergenPreferences.none);
      when(
        () => userService.updateAllergenPreferences(
          any(),
          builtOn: any(named: 'builtOn'),
        ),
      ).thenAnswer((_) async => false);
      await pumpView(tester);

      await tapEgg(tester);
      await tester.tap(find.text(sv.ownAllergenConsentAgree));
      await tester.pumpAndSettle();
      verify(
        () => userService.updateAllergenPreferences(
          any(),
          builtOn: any(named: 'builtOn'),
        ),
      ).called(1);
      expect(find.text(sv.allergenUsuallyRule), findsNothing);
    });

    testWidgets('a diet stored first does not use up the explanation', (
      tester,
    ) async {
      stubOwnPreferences(userService, UserAllergenPreferences.none);
      await pumpView(tester);

      await openTab(tester, sv.allergenSectionDietary);
      await tester.tap(
        gridCell(AllergenPreferenceOptions.dietary['vegansk']!),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(sv.ownAllergenConsentAgree));
      await tester.pumpAndSettle();
      expect(lastSaved().trackedDietary, {'vegansk'});
      expect(find.text(sv.allergenUsuallyRule), findsNothing);

      await openTab(tester, sv.allergenSectionAllergens);
      await tapEgg(tester);
      expect(find.text(sv.ownAllergenConsentTitle), findsNothing);
      expect(find.text(sv.allergenUsuallyRule), findsOneWidget);
    });

    testWidgets('the explanation can be opened again from the page', (
      tester,
    ) async {
      stubOwnPreferences(userService, UserAllergenPreferences.none);
      await pumpView(tester);

      final row = find.text(sv.allergenUsuallyTitle);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(sv.allergenUsuallyRule), findsOneWidget);
      expect(find.text(sv.allergenUsuallyPackage), findsOneWidget);
      expect(find.text(sv.allergenUsuallyUnchecked), findsOneWidget);
    });

    testWidgets('a list stored without a record shows nothing ticked, and '
        'ticking asks the ordinary question', (tester) async {
      stubOwnPreferences(
        userService,
        UserAllergenPreferences.fromOwnSettings(const {
          'trackedAllergens': ['ägg', 'gluten'],
          'trackedDietary': ['vegansk'],
        }),
      );
      await pumpView(tester);

      expect(eggTicked(tester), isFalse);
      expect(
        summaryText(tester),
        '${sv.allergenSummaryAllergens} ${sv.allergenSummaryNone}.\n'
        '${sv.allergenSummaryDietary} ${sv.allergenSummaryNone}.',
      );

      await tapEgg(tester);
      expect(find.text(sv.ownAllergenConsentTitle), findsOneWidget);
      await tester.tap(find.text(sv.ownAllergenConsentAgree));
      await tester.pumpAndSettle();

      final saved = lastSaved();
      expect(saved.trackedAllergens, {'ägg'});
      expect(saved.hasOwnConsent, isTrue);
    });

    testWidgets('unread settings show no checkboxes and nothing to save', (
      tester,
    ) async {
      when(() => userService.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'u1',
          displayName: 'Test',
          email: 'test@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
        ),
      );
      when(userService.retryLoadProfile).thenAnswer((_) async {});
      await pumpView(tester);

      expect(find.text(sv.ownAllergenUnread), findsOneWidget);
      expect(find.byType(ButleryCheckboxGrid), findsNothing);

      await tester.tap(find.text(sv.commonRetry));
      await tester.pumpAndSettle();

      verify(userService.retryLoadProfile).called(1);
      verifyNever(
        () => userService.updateAllergenPreferences(
          any(),
          builtOn: any(named: 'builtOn'),
        ),
      );
    });
  });

  testWidgets('the settings are rows, not switch tiles', (tester) async {
    await pumpView(tester);

    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(ButleryListSection), findsWidgets);
  });
}
