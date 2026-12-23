/// Widget tests for LoadMenuBottomSheet (menu_load_dialog.dart).
///
/// Covers these observable behaviours:
///   1. Initial render shows the localized header + close button.
///   2. While `refreshSavedMenus` is in flight, a spinner is shown.
///   3. Empty result list renders the StateWidget.empty branch with the
///      localized "Inga sparade menyer" copy.
///   4. Populated result list renders one item row per saved menu and the
///      onTap callback invokes `viewModel.loadSavedMenu(menu.key)`.
///   5. Delete removes the row at once with Ångra and commits afterwards
///      (BUT-2145).
///
/// The viewmodel is faked via mocktail.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/viewmodels/menu/own_weeks_viewmodel.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_state_manager.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_load_dialog.dart';
import 'package:butlery/widgets/menu/veckomeny_dialogs.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';

class _FakeMenuViewModel extends Mock implements MenuViewModel {}

/// Every sheet asks for the share marks on open, so each test starts from
/// "nothing shared"; a test passes what it needs.
_FakeMenuViewModel _vm({
  Map<String, Set<String>> shares = const {},
  bool sharesFail = false,
  bool dropProfiles = false,
}) {
  final vm = _FakeMenuViewModel();
  when(() => vm.getOwnMenuShares()).thenAnswer(
    (_) async => sharesFail ? throw Exception('offline') : shares,
  );
  when(() => vm.getShareRecipientProfiles(any())).thenAnswer(
    (inv) async => [
      for (final id in (inv.positionalArguments.first as List<String>).take(
        dropProfiles ? 1 : 99,
      ))
        UserProfile.fromMap(id, {'displayName': 'Person $id'}),
    ],
  );
  return vm;
}

/// Wraps the sheet in a MaterialApp with Swedish l10n so `context.l10n.*` works.
/// Scaffold is included because `_loadMenu` calls `ScaffoldMessenger.of`.
Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(body: child),
);

SavedMenuInfo _menu({
  String key = 'k1',
  String name = 'Veckomeny',
  int recipeCount = 5,
  String comment = '',
}) => SavedMenuInfo(
  key: key,
  name: name,
  savedDate: DateTime(2026, 5, 23),
  recipeCount: recipeCount,
  comment: comment,
);

void main() {
  group('LoadMenuBottomSheet', () {
    testWidgets('marks only menus shared from here, and a tap names them', (
      tester,
    ) async {
      final vm = _vm(
        shares: {
          'k1': {'u1', 'u2'},
        },
      );
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(
        () => vm.savedMenus,
      ).thenReturn([_menu(), _menu(key: 'k2', name: 'Annan')]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      expect(find.text('Delad'), findsOneWidget);
      expect(find.text('Sparad tidigare'), findsNWidgets(2));

      verifyNever(() => vm.getShareRecipientProfiles(any()));

      await tester.tap(find.text('Delad'));
      await tester.pumpAndSettle();

      expect(find.text('Veckomeny är delad med'), findsOneWidget);
      expect(find.text('Person u1'), findsOneWidget);
      expect(find.text('Person u2'), findsOneWidget);
    });

    testWidgets('a failed shares query only hides the marks', (tester) async {
      final vm = _vm(
        shares: {
          'k1': {'u1'},
        },
        sharesFail: true,
      );
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([_menu()]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      expect(find.text('Veckomeny'), findsOneWidget);
      expect(find.text('Delad'), findsNothing);
    });

    testWidgets('names the gap when a profile cannot be shown', (tester) async {
      final vm = _vm(
        shares: {
          'k1': {'u1', 'u2'},
        },
        dropProfiles: true,
      );
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([_menu()]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delad'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Person u'), findsOneWidget);
      expect(
        find.text('Några personer går inte att visa just nu.'),
        findsOneWidget,
      );
    });

    testWidgets('renders header with title and close button after load', (
      tester,
    ) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn(<SavedMenuInfo>[]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      // Swedish locale: "Mallar och sparade menyer" + "Stäng"
      expect(find.text('Mallar och sparade menyer'), findsOneWidget);
      expect(find.widgetWithText(ButleryTextButton, 'Stäng'), findsOneWidget);
      // Header and empty state both show the folder glyph (P7-U08).
      expect(find.byIcon(ButleryIcons.folder), findsNWidgets(2));
    });

    testWidgets(
      'shows the plate line while refreshSavedMenus is in flight',
      (tester) async {
        final vm = _vm();
        final completer = Completer<void>();
        when(() => vm.refreshSavedMenus()).thenAnswer((_) => completer.future);
        when(() => vm.savedMenus).thenReturn(<SavedMenuInfo>[]);

        await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
        // One frame for initState's setState(_isLoading = true) to land.
        await tester.pump();

        expect(find.byType(PlateLine), findsOneWidget);

        // Unblock so pumpAndSettle in subsequent assertions doesn't hang.
        completer.complete();
        await tester.pumpAndSettle();
        expect(find.byType(PlateLine), findsNothing);
      },
    );

    testWidgets('empty saved-menus list renders the StateWidget.empty branch', (
      tester,
    ) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn(<SavedMenuInfo>[]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      // "Inga sparade menyer" comes from menuNoSavedMenus, "Stäng" from
      // commonClose (used by both header AND empty-state action button → 2x).
      expect(find.text('Inga sparade menyer'), findsOneWidget);
      expect(find.byType(StateWidget), findsOneWidget);
      // Header close + StateWidget close action = 2 occurrences.
      expect(find.text('Stäng'), findsNWidgets(2));
    });

    testWidgets('a failed load shows an error with retry, not "Inga sparade"', (
      tester,
    ) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenThrow(Exception('offline'));
      when(() => vm.savedMenus).thenReturn(<SavedMenuInfo>[]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      expect(find.text('Inga sparade menyer'), findsNothing);
      expect(
        find.text('Vi kunde inte hämta dina sparade menyer.'),
        findsOneWidget,
      );
      expect(find.text('Försök igen'), findsOneWidget);
    });

    testWidgets('Försök igen loads again and shows the menus when it works', (
      tester,
    ) async {
      final vm = _vm();
      var calls = 0;
      when(() => vm.refreshSavedMenus()).thenAnswer((_) {
        calls++;
        return calls == 1
            ? Future<void>.error(Exception('offline'))
            : Future<void>.value();
      });
      when(
        () => vm.savedMenus,
      ).thenReturn([_menu(key: 'a', name: 'Veckomeny v.45')]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();
      expect(find.text('Veckomeny v.45'), findsNothing);

      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('Veckomeny v.45'), findsOneWidget);
      expect(find.text('Försök igen'), findsNothing);
    });

    testWidgets('populated list renders one item row per saved menu', (
      tester,
    ) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([
        _menu(key: 'a', name: 'Veckomeny v.45'),
        _menu(key: 'b', name: 'Helgmiddag'),
      ]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      expect(find.text('Veckomeny v.45'), findsOneWidget);
      expect(find.text('Helgmiddag'), findsOneWidget);
      expect(find.byType(ButleryItemRow), findsNWidgets(2));
      // Subtitle uses menuSavedEarlier = "Sparad tidigare", one per tile.
      expect(find.text('Sparad tidigare'), findsNWidgets(2));
    });

    // SKIP: SavedMenuInfo.name is a non-nullable String, but the production
    // widget defensively coalesces `menu.name ?? l10n.menuUnnamed` because the
    // parameter type is `dynamic`. Exercising the null branch requires either
    // a List<dynamic> typed contrary to the savedMenus getter, or modifying
    // production. Branch is dead-code-ish; not worth the scaffolding.
    testWidgets(
      'null menu.name fallback to "Namnlös meny" (SKIP — dead branch)',
      skip: true,
      (tester) async {},
    );

    testWidgets(
      'tapping a list item invokes viewModel.loadSavedMenu with the menu key',
      (tester) async {
        final vm = _vm();
        when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
        when(
          () => vm.savedMenus,
        ).thenReturn([_menu(key: 'menu-42', name: 'Måndag')]);
        // success branch resolves; Navigator.pop is invoked too — Scaffold +
        // dialog route absent so the pop is a no-op route-pop on root.
        when(() => vm.loadSavedMenu('menu-42')).thenAnswer((_) async => true);
        when(() => vm.error).thenReturn(null);

        await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Måndag'));
        await tester.pump(); // allow async gap
        await tester.pump();

        verify(() => vm.loadSavedMenu('menu-42')).called(1);
      },
    );

    testWidgets(
      'the menu "Ladda" row also delegates to loadSavedMenu',
      (tester) async {
        final vm = _vm();
        when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
        when(() => vm.savedMenus).thenReturn([_menu(key: 'k1', name: 'M1')]);
        when(() => vm.loadSavedMenu('k1')).thenAnswer((_) async => true);
        when(() => vm.error).thenReturn(null);

        await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(ButleryMenu<String>));
        await tester.pumpAndSettle();

        // Popup label "Ladda meny" comes from menuLoad
        expect(find.text('Ladda meny'), findsOneWidget);
        await tester.tap(find.text('Ladda meny'));
        await tester.pump();
        await tester.pump();

        verify(() => vm.loadSavedMenu('k1')).called(1);
      },
    );

    group('BUT-2145: delete is immediate with Ångra', () {
      _FakeMenuViewModel deletableVm() {
        final vm = _vm();
        when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
        when(() => vm.savedMenus).thenReturn([
          _menu(key: 'k1', name: 'M1'),
          _menu(key: 'k2', name: 'M2'),
        ]);
        when(() => vm.deleteSavedMenu(any())).thenAnswer((_) async => true);
        when(() => vm.error).thenReturn(null);
        return vm;
      }

      Future<void> deleteFirst(WidgetTester tester) async {
        await tester.tap(find.byType(ButleryMenu<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ta bort'));
        await tester.pump();
        await tester.pump();
      }

      testWidgets(
        'the row leaves at once, with no dialog, and Ångra brings it back '
        'without deleting',
        (tester) async {
          final vm = deletableVm();
          await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
          await tester.pumpAndSettle();

          await deleteFirst(tester);

          expect(find.byType(AlertDialog), findsNothing);
          expect(find.text('M1'), findsNothing);
          expect(find.text('M2'), findsOneWidget);
          expect(find.text('Menyn ”M1” raderad'), findsOneWidget);

          await tester.pumpAndSettle();
          await tester.tap(find.text('Ångra'));
          await tester.pumpAndSettle();

          expect(find.text('M1'), findsOneWidget);
          verifyNever(() => vm.deleteSavedMenu(any()));
        },
      );

      testWidgets('the delete commits once the undo window has run out', (
        tester,
      ) async {
        final vm = deletableVm();
        await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
        await tester.pumpAndSettle();

        await deleteFirst(tester);
        verifyNever(() => vm.deleteSavedMenu(any()));

        await tester.pump(const Duration(seconds: 7));
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();

        verify(() => vm.deleteSavedMenu('k1')).called(1);
        expect(find.text('M1'), findsNothing);
      });

      testWidgets('a failed delete puts the row back and says so', (
        tester,
      ) async {
        final vm = deletableVm();
        when(() => vm.deleteSavedMenu(any())).thenAnswer((_) async => false);
        await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
        await tester.pumpAndSettle();

        await deleteFirst(tester);
        await tester.pump(const Duration(seconds: 7));
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();

        expect(find.text('M1'), findsOneWidget);
        expect(find.textContaining('Kunde inte radera meny'), findsOneWidget);
      });

      testWidgets('a delete that fails after the sheet was closed still says '
          'so', (tester) async {
        final vm = deletableVm();
        when(() => vm.deleteSavedMenu(any())).thenAnswer((_) async => false);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('sv'),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => LoadMenuBottomSheet(viewModel: vm),
                  ),
                  child: const Text('Öppna'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Öppna'));
        await tester.pumpAndSettle();

        await deleteFirst(tester);
        Navigator.of(tester.element(find.byType(LoadMenuBottomSheet))).pop();
        await tester.pumpAndSettle();
        expect(
          find.byType(LoadMenuBottomSheet),
          findsNothing,
          reason: 'premise: the sheet is gone before the delete commits',
        );
        verifyNever(() => vm.deleteSavedMenu(any()));

        await tester.pump(const Duration(seconds: 7));
        await tester.pump(const Duration(seconds: 7));
        await tester.pumpAndSettle();

        verify(() => vm.deleteSavedMenu('k1')).called(1);
        expect(find.textContaining('Kunde inte radera meny'), findsOneWidget);
      });
    });
  });

  group('LoadMenuBottomSheet week templates (BUT-2522)', () {
    SavedMenuInfo template() => SavedMenuInfo(
      key: 't1',
      name: 'Sommarveckan',
      savedDate: DateTime(2026, 11, 23),
      recipeCount: 0,
      comment: '',
      templateEntries: const [
        WeekTemplateEntry(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Linsgryta',
        ),
        WeekTemplateEntry(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipeId: 'r2',
          recipeTitle: 'Laxpasta',
        ),
      ],
    );

    testWidgets('templates and saved menus are listed under their own '
        'headings', (tester) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([_menu(), template()]);

      await tester.pumpWidget(_wrap(LoadMenuBottomSheet(viewModel: vm)));
      await tester.pumpAndSettle();

      expect(find.text('MINA MALLAR'), findsOneWidget);
      expect(find.text('SPARADE VECKOR'), findsOneWidget);
      expect(find.text('Hel vecka · 2 rätter'), findsOneWidget);
      final mine = tester.getTopLeft(find.text('Sommarveckan')).dy;
      final saved = tester.getTopLeft(find.text('Veckomeny')).dy;
      expect(mine, lessThan(saved));
    });

    testWidgets('tapping a template hands it to the preview, never to the '
        'menu loader', (tester) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([template()]);
      SavedMenuInfo? used;

      await tester.pumpWidget(
        _wrap(
          LoadMenuBottomSheet(
            viewModel: vm,
            onUseWeekTemplate: (t) => used = t,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sommarveckan'));
      await tester.pumpAndSettle();

      expect(used?.key, 't1');
      verifyNever(() => vm.loadSavedMenu(any()));
    });

    testWidgets('renaming a template saves the new name and shows it', (
      tester,
    ) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([template()]);
      final renames = <(String, String)>[];

      await tester.pumpWidget(
        _wrap(
          LoadMenuBottomSheet(
            viewModel: vm,
            onUseWeekTemplate: (_) {},
            onRenameWeekTemplate: (id, name) async {
              renames.add((id, name));
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fler åtgärder').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Döp om'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Vinterveckan');
      await tester.tap(find.text('Spara'));
      await tester.pumpAndSettle();

      expect(renames, [('t1', 'Vinterveckan')]);
      expect(find.text('Vinterveckan'), findsOneWidget);
      expect(find.text('Sommarveckan'), findsNothing);
    });

    testWidgets('the sheet opened from the week menu passes both template '
        'actions through', (tester) async {
      final vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn([template()]);
      final used = <String>[];
      final renames = <(String, String)>[];

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => VeckomenyDialogs.showLoadMenuBottomSheet(
                context,
                viewModel: vm,
                onUseWeekTemplate: (t) => used.add(t.key),
                onRenameWeekTemplate: (id, name) async {
                  renames.add((id, name));
                  return true;
                },
              ),
              child: const Text('Öppna'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Öppna'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fler åtgärder').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Döp om'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Vinterveckan');
      await tester.tap(find.text('Spara'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vinterveckan'));
      await tester.pumpAndSettle();

      expect(renames, [('t1', 'Vinterveckan')]);
      expect(used, ['t1']);
    });
  });

  ownWeeksTests();
}

class _FakeOwnWeeksReader implements OwnUpcomingWeeksReader {
  _FakeOwnWeeksReader(this.weeks);
  List<WeeklyMenuPlan> weeks;
  Object? error;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<List<WeeklyMenuPlan>> fetchOwnUpcomingWeeks({
    required String userId,
    required DateTime fromWeekStart,
    int limit = 12,
  }) async {
    calls++;
    await gate?.future;
    final e = error;
    if (e != null) throw e;
    return weeks;
  }
}

WeeklyMenuPlan _ownWeek(DateTime monday, int dishes) =>
    WeeklyMenuPlan.empty(userId: 'me', date: monday).copyWith(
      entries: [
        for (var i = 0; i < dishes; i++)
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.values[i % 7],
            slot: MealSlot.middag,
            recipeId: 'r$i',
            recipeTitle: 'Rätt $i',
          ),
      ],
    );

OwnWeeksViewModel _ownWeeksVm(
  _FakeOwnWeeksReader reader, {
  String? householdId = 'hh-1',
  bool adult = true,
}) => OwnWeeksViewModel(
  reader: reader,
  scope: HouseholdWeekScope(
    enabled: () => true,
    resolve: (_) async => householdId,
  ),
  currentUserId: () => 'me',
  isAdult: () => adult,
  now: () => DateTime(2026, 12, 9, 12),
);

void ownWeeksTests() {
  group('LoadMenuBottomSheet own weeks (hushållet del 5a-ii)', () {
    final w52 = DateTime(2026, 12, 21); // ISO week 52
    final w53 = DateTime(2026, 12, 28);

    late _FakeMenuViewModel vm;

    setUp(() {
      vm = _vm();
      when(() => vm.refreshSavedMenus()).thenAnswer((_) async {});
      when(() => vm.savedMenus).thenReturn(<SavedMenuInfo>[]);
    });

    Future<void> pumpSheet(
      WidgetTester tester,
      OwnWeeksViewModel? own, {
      ValueChanged<WeeklyMenuPlan>? onUse,
    }) async {
      await tester.pumpWidget(
        _wrap(
          LoadMenuBottomSheet(
            viewModel: vm,
            ownWeeksViewModel: own,
            onUseOwnWeek: onUse,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists each own week under "Dina egna veckor" with its dish '
        'count', (tester) async {
      final own = _ownWeeksVm(
        _FakeOwnWeeksReader([_ownWeek(w52, 5), _ownWeek(w53, 1)]),
      );
      addTearDown(own.dispose);

      await pumpSheet(tester, own, onUse: (_) {});

      expect(find.text('DINA EGNA VECKOR'), findsOneWidget);
      expect(find.text('Vecka 52'), findsOneWidget);
      expect(find.text('Vecka 53'), findsOneWidget);
      expect(find.text('Hel vecka · 5 rätter'), findsOneWidget);
      expect(find.text('Hel vecka · 1 rätt'), findsOneWidget);
      expect(find.text('Inga sparade menyer'), findsNothing);
    });

    testWidgets('a row is one tappable button that announces its week once', (
      tester,
    ) async {
      final own = _ownWeeksVm(_FakeOwnWeeksReader([_ownWeek(w52, 5)]));
      addTearDown(own.dispose);
      final handle = tester.ensureSemantics();
      try {
        await pumpSheet(tester, own, onUse: (_) {});

        final node = tester.getSemantics(
          find.bySemanticsLabel(RegExp(r'Vecka 52')),
        );
        expect(node.flagsCollection.isButton, isTrue);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        expect('Vecka 52'.allMatches(node.label).length, 1);
        expect('Hel vecka · 5 rätter'.allMatches(node.label).length, 1);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('tapping a week closes the sheet and hands over that week', (
      tester,
    ) async {
      final plan52 = _ownWeek(w52, 5);
      final own = _ownWeeksVm(_FakeOwnWeeksReader([plan52, _ownWeek(w53, 2)]));
      addTearDown(own.dispose);
      WeeklyMenuPlan? used;

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => LoadMenuBottomSheet(
                  viewModel: vm,
                  ownWeeksViewModel: own,
                  onUseOwnWeek: (w) => used = w,
                ),
              ),
              child: const Text('Öppna'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Öppna'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vecka 52'));
      await tester.pumpAndSettle();

      expect(used?.id, plan52.id);
      expect(find.byType(LoadMenuBottomSheet), findsNothing);
      verifyNever(() => vm.loadSavedMenu(any()));
    });

    testWidgets('own weeks and saved menus share the sheet, the saved menus '
        'under "Sparade veckor"', (tester) async {
      when(() => vm.savedMenus).thenReturn([_menu(name: 'Veckomeny v.45')]);
      final own = _ownWeeksVm(_FakeOwnWeeksReader([_ownWeek(w52, 5)]));
      addTearDown(own.dispose);

      await pumpSheet(tester, own, onUse: (_) {});

      expect(find.text('SPARADE VECKOR'), findsOneWidget);
      final ownTop = tester.getTopLeft(find.text('Vecka 52')).dy;
      final label = tester.getTopLeft(find.text('SPARADE VECKOR')).dy;
      final saved = tester.getTopLeft(find.text('Veckomeny v.45')).dy;
      expect(ownTop, lessThan(label));
      expect(label, lessThan(saved));
    });

    testWidgets('without own weeks a plain saved menu has no "Sparade veckor" '
        'label', (tester) async {
      when(() => vm.savedMenus).thenReturn([_menu(name: 'Veckomeny v.45')]);

      await pumpSheet(tester, null);

      expect(find.text('Veckomeny v.45'), findsOneWidget);
      expect(find.text('SPARADE VECKOR'), findsNothing);
    });

    testWidgets('a household that applies but holds no own weeks shows the '
        'plain empty state', (tester) async {
      final own = _ownWeeksVm(_FakeOwnWeeksReader([]));
      addTearDown(own.dispose);

      await pumpSheet(tester, own, onUse: (_) {});

      expect(find.text('Inga sparade menyer'), findsOneWidget);
      expect(find.text('DINA EGNA VECKOR'), findsNothing);
    });

    // One sheet per case: a second pumpWidget would keep the first State and
    // its view model, and the second case would test nothing.
    for (final (name, build) in [
      (
        'without a household',
        () => _ownWeeksVm(
          _FakeOwnWeeksReader([_ownWeek(w52, 5)]),
          householdId: null,
        ),
      ),
      (
        'for a teen',
        () =>
            _ownWeeksVm(_FakeOwnWeeksReader([_ownWeek(w52, 5)]), adult: false),
      ),
    ]) {
      testWidgets('a section that is not ready draws nothing $name', (
        tester,
      ) async {
        final own = build();
        addTearDown(own.dispose);
        await pumpSheet(tester, own, onUse: (_) {});

        expect(own.state, OwnWeeksState.hidden);
        expect(find.text('DINA EGNA VECKOR'), findsNothing);
        expect(find.text('Vecka 52'), findsNothing);
        expect(find.text('Inga sparade menyer'), findsOneWidget);
      });
    }

    testWidgets('a failed read shows a retry row that reads again', (
      tester,
    ) async {
      final reader = _FakeOwnWeeksReader([_ownWeek(w52, 5)])
        ..error = Exception('offline');
      final own = _ownWeeksVm(reader);
      addTearDown(own.dispose);

      await pumpSheet(tester, own, onUse: (_) {});

      expect(find.text('DINA EGNA VECKOR'), findsOneWidget);
      expect(
        find.text('Dina egna veckor gick inte att hämta.'),
        findsOneWidget,
      );
      expect(find.text('Inga sparade menyer'), findsNothing);

      reader.error = null;
      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      expect(reader.calls, 2);
      expect(find.text('Vecka 52'), findsOneWidget);
      expect(find.text('Dina egna veckor gick inte att hämta.'), findsNothing);
    });

    testWidgets('an empty sheet shows the loading message, not "Inga sparade '
        'menyer", until the own weeks have answered', (tester) async {
      final gate = Completer<void>();
      final reader = _FakeOwnWeeksReader([])..gate = gate;
      final own = _ownWeeksVm(reader);
      addTearDown(own.dispose);

      await tester.pumpWidget(
        _wrap(
          LoadMenuBottomSheet(
            viewModel: vm,
            ownWeeksViewModel: own,
            onUseOwnWeek: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(reader.calls, 1, reason: 'premise: the read is in flight');
      expect(find.text('Hämtar sparade menyer …'), findsOneWidget);
      expect(find.text('Inga sparade menyer'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Hämtar sparade menyer …'), findsNothing);
      expect(find.text('Inga sparade menyer'), findsOneWidget);
    });

    testWidgets('an empty sheet whose own weeks arrive shows them and no '
        'empty state', (tester) async {
      final gate = Completer<void>();
      final reader = _FakeOwnWeeksReader([_ownWeek(w52, 5)])..gate = gate;
      final own = _ownWeeksVm(reader);
      addTearDown(own.dispose);

      await tester.pumpWidget(
        _wrap(
          LoadMenuBottomSheet(
            viewModel: vm,
            ownWeeksViewModel: own,
            onUseOwnWeek: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Hämtar sparade menyer …'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Vecka 52'), findsOneWidget);
      expect(find.text('Inga sparade menyer'), findsNothing);
      expect(find.text('Hämtar sparade menyer …'), findsNothing);
    });

    testWidgets('without onUseOwnWeek the sheet never asks for own weeks', (
      tester,
    ) async {
      final reader = _FakeOwnWeeksReader([_ownWeek(w52, 5)]);
      final own = _ownWeeksVm(reader);
      addTearDown(own.dispose);

      await pumpSheet(tester, own);

      expect(reader.calls, 0);
      expect(find.text('Vecka 52'), findsNothing);
    });
  });
}
