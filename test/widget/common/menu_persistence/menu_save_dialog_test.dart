/// Widget tests for SaveMenuDialog (menu_save_dialog.dart).
///
/// Behaviours covered:
///   1. Title + summary line render from l10n with the viewmodel's counts.
///   2. Name + comment + share fields are present with the right labels.
///   3. Toggling the share switch reveals friend selection + share message.
///   4. Empty `availableFriends` shows the localized "no friends" copy.
///   5. Name validation: empty submit produces the localized error.
///   6. Successful save calls viewModel.saveMenuWithNameAndComment with the
///      typed-in name, comment, share flag, and selected friend ids.
///
/// Mocktail fakes the MenuViewModel. We use a large surface (1200x1800) so
/// the AlertDialog + nested SingleChildScrollView/ListView don't trip the
/// intrinsic-dimension test pass when the share section unfolds.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_save_dialog.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';

class _FakeMenuViewModel extends Mock implements MenuViewModel {}

class _FakeFriend {
  _FakeFriend(this.uid, this.displayName);
  final String uid;
  final String displayName;
}

/// Wraps a child in MaterialApp with sv locale + l10n delegates.
Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(body: child),
);

/// AlertDialog + nested scroll viewports want generous logical pixels in
/// flutter_test or the intrinsic pass throws. Matches the helper from
/// confirmation_dialogs_test.dart.
void _useLargeSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1200, 1800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Builds a Trigger that opens the SaveMenuDialog inside a route — needed so
/// `Navigator.pop(context)` from the dialog has somewhere to pop to and so
/// `ScaffoldMessenger.of` resolves in the dialog's tree.
Widget _trigger({
  required MenuViewModel vm,
  List<dynamic>? friends,
  List<WeekTemplateEntry> weekEntries = const [],
}) {
  return Builder(
    builder: (ctx) => ElevatedButton(
      onPressed: () => showDialog<void>(
        context: ctx,
        builder: (_) => SaveMenuDialog(
          viewModel: vm,
          availableFriends: friends,
          weekEntries: weekEntries,
        ),
      ),
      child: const Text('Show'),
    ),
  );
}

MenuViewModel _vm({
  int totalRecipes = 7,
  int categories = 3,
  String? error,
}) {
  final vm = _FakeMenuViewModel();
  when(() => vm.countWithoutSwapped).thenReturn(totalRecipes);
  // `menu` returns Map<String, List<Recipe>> — its .length is what the
  // dialog reads for the category count.
  when(() => vm.menu).thenReturn({
    for (var i = 0; i < categories; i++) 'cat$i': const <Recipe>[],
  });
  when(() => vm.error).thenReturn(error);
  return vm;
}

void main() {
  group('SaveMenuDialog', () {
    testWidgets('renders title, summary line, and the three core fields', (
      tester,
    ) async {
      _useLargeSurface(tester);
      final vm = _vm(totalRecipes: 7, categories: 3);

      await tester.pumpWidget(_wrap(_trigger(vm: vm)));
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();

      // Title from menuSaveTitle
      expect(find.text('Spara meny'), findsOneWidget);
      // Summary line from menuToSave + menuRecipesInCategories
      expect(find.text('Meny att spara'), findsOneWidget);
      expect(find.text('7 recept i 3 kategorier'), findsOneWidget);

      // Name + comment labels
      expect(find.text('Menynamn'), findsOneWidget);
      expect(find.text('Kommentar (valfritt)'), findsOneWidget);

      // Share switch label
      expect(find.text('Dela med vänner'), findsOneWidget);
    });

    testWidgets('share section is hidden until the switch is toggled on', (
      tester,
    ) async {
      _useLargeSurface(tester);
      final vm = _vm();

      await tester.pumpWidget(_wrap(_trigger(vm: vm)));
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();

      // Off by default → friend-selection header absent.
      expect(find.text('Välj vänner att dela med'), findsNothing);
      expect(find.byType(Switch), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('Välj vänner att dela med'), findsOneWidget);
      // menuShareMessageLabel
      expect(find.text('Delningsmeddelande'), findsOneWidget);
    });

    testWidgets(
      'empty availableFriends list shows the localized "no friends" copy',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();

        await tester.pumpWidget(_wrap(_trigger(vm: vm, friends: const [])));
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        expect(find.text('Inga vänner tillgängliga'), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text('Inga vänner tillgängliga'),
            matching: find.byType(ButlerySheetListCard),
          ),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byType(Switch),
            matching: find.byType(ButlerySheetCard),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'non-empty availableFriends renders one ButleryCheckboxTile per friend',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();
        final friends = [
          _FakeFriend('u1', 'Anna'),
          _FakeFriend('u2', 'Bertil'),
        ];

        await tester.pumpWidget(_wrap(_trigger(vm: vm, friends: friends)));
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        expect(find.byType(ButleryCheckboxTile), findsNWidgets(2));
        expect(find.text('Anna'), findsOneWidget);
        expect(find.text('Bertil'), findsOneWidget);
      },
    );

    testWidgets(
      'submitting an empty name triggers the localized required-field error',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();

        await tester.pumpWidget(_wrap(_trigger(vm: vm)));
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        // Tap the Spara button without filling the name.
        await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
        await tester.pumpAndSettle();

        // FormValidators.required wraps the fieldName in
        // validationFieldCannotBeEmpty → "{fieldName} får inte vara tom". The
        // dialog passes menuNameRequired ("Menynamn krävs") as the fieldName,
        // so the rendered error is the composed string below.
        expect(find.text('Menynamn krävs får inte vara tom'), findsOneWidget);
        // saveMenuWithNameAndComment must NOT have been called.
        verifyNever(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
          ),
        );
      },
    );

    testWidgets(
      'valid submit forwards name, comment, and share state to the viewmodel',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();
        when(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
          ),
        ).thenAnswer((_) async => true);

        await tester.pumpWidget(_wrap(_trigger(vm: vm)));
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        // Fill name + comment. Two TextFormFields visible (no share section).
        final fields = find.byType(TextFormField);
        expect(fields, findsNWidgets(2));
        await tester.enterText(fields.at(0), 'Min veckomeny');
        await tester.enterText(fields.at(1), 'God och billig');

        await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
        await tester.pump(); // start save
        await tester.pump(); // resolve future

        final captured = verify(
          () => vm.saveMenuWithNameAndComment(
            captureAny(),
            captureAny(),
            shareWithFriends: captureAny(named: 'shareWithFriends'),
            selectedFriendIds: captureAny(named: 'selectedFriendIds'),
            shareMessage: captureAny(named: 'shareMessage'),
          ),
        ).captured;

        expect(captured[0], 'Min veckomeny');
        expect(captured[1], 'God och billig');
        expect(captured[2], false); // shareWithFriends default
        expect(captured[3], <String>[]); // no selected friend ids
        // Default share message is menuShareDefaultMessage.
        expect(captured[4], 'Ta gärna en titt på min veckomeny.');
      },
    );

    testWidgets(
      'checking a friend includes their uid in the selectedFriendIds arg',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();
        when(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
          ),
        ).thenAnswer((_) async => true);

        await tester.pumpWidget(
          _wrap(
            _trigger(
              vm: vm,
              friends: [_FakeFriend('u1', 'Anna'), _FakeFriend('u2', 'Bertil')],
            ),
          ),
        );
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        // Fill name (required), then toggle share + check Bertil.
        await tester.enterText(find.byType(TextFormField).at(0), 'Veckomeny');
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Bertil'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
        await tester.pump();
        await tester.pump();

        final captured = verify(
          () => vm.saveMenuWithNameAndComment(
            captureAny(),
            captureAny(),
            shareWithFriends: captureAny(named: 'shareWithFriends'),
            selectedFriendIds: captureAny(named: 'selectedFriendIds'),
            shareMessage: captureAny(named: 'shareMessage'),
          ),
        ).captured;
        expect(captured[2], true);
        expect(captured[3], ['u2']);
      },
    );

    testWidgets(
      'the week places handed to the dialog reach the share call',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();
        when(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
            weekEntries: any(named: 'weekEntries'),
          ),
        ).thenAnswer((_) async => true);
        const entries = [
          WeekTemplateEntry(
            day: DayOfWeek.tue,
            slot: MealSlot.lunch,
            recipeId: 'r1',
            recipeTitle: '',
          ),
        ];

        await tester.pumpWidget(
          _wrap(_trigger(vm: vm, weekEntries: entries)),
        );
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).at(0), 'Veckomeny');
        await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
        await tester.pump();
        await tester.pump();

        final sent =
            verify(
                  () => vm.saveMenuWithNameAndComment(
                    any(),
                    any(),
                    shareWithFriends: any(named: 'shareWithFriends'),
                    selectedFriendIds: any(named: 'selectedFriendIds'),
                    shareMessage: any(named: 'shareMessage'),
                    weekEntries: captureAny(named: 'weekEntries'),
                  ),
                ).captured.single
                as List<WeekTemplateEntry>;
        expect(sent.single.day, DayOfWeek.tue);
        expect(sent.single.slot, MealSlot.lunch);
        expect(sent.single.recipeId, 'r1');
      },
    );

    testWidgets(
      'while saving, Spara keeps its name, shows the plate line and ignores '
      'a second tap',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();
        final pending = Completer<bool>();
        when(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
          ),
        ).thenAnswer((_) => pending.future);

        await tester.pumpWidget(_wrap(_trigger(vm: vm)));
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).at(0), 'Veckomeny');
        await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
        await tester.pump();

        expect(find.widgetWithText(FilledButton, 'Spara'), findsOneWidget);
        expect(find.text('Sparar …'), findsNothing);
        expect(find.byType(ButtonPlateLine), findsOneWidget);

        await tester.tap(
          find.widgetWithText(FilledButton, 'Spara'),
          warnIfMissed: false,
        );
        // Keyboard activation reaches onPressed without a pointer hit-test.
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Spara'))
            .onPressed
            ?.call();
        await tester.pump();
        verify(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
          ),
        ).called(1);

        // A cancel mid-save would pop the dialog while the write is still in
        // flight, leaving the caller without the outcome.
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, 'Avbryt'))
              .onPressed,
          isNull,
        );
        await tester.tap(
          find.widgetWithText(TextButton, 'Avbryt'),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(find.byType(SaveMenuDialog), findsOneWidget);

        pending.complete(true);
        await tester.pumpAndSettle();
        expect(find.byType(SaveMenuDialog), findsNothing);
      },
    );

    testWidgets(
      'cancel button pops the dialog without invoking the viewmodel',
      (tester) async {
        _useLargeSurface(tester);
        final vm = _vm();

        await tester.pumpWidget(_wrap(_trigger(vm: vm)));
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();

        expect(find.byType(SaveMenuDialog), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Avbryt'));
        await tester.pumpAndSettle();

        expect(find.byType(SaveMenuDialog), findsNothing);
        verifyNever(
          () => vm.saveMenuWithNameAndComment(
            any(),
            any(),
            shareWithFriends: any(named: 'shareWithFriends'),
            selectedFriendIds: any(named: 'selectedFriendIds'),
            shareMessage: any(named: 'shareMessage'),
          ),
        );
      },
    );

    testWidgets('a failed save keeps the dialog and what was typed', (
      tester,
    ) async {
      _useLargeSurface(tester);
      final vm = _vm(error: 'Gick inte att spara');
      final answers = [false, true];
      when(
        () => vm.saveMenuWithNameAndComment(
          any(),
          any(),
          shareWithFriends: any(named: 'shareWithFriends'),
          selectedFriendIds: any(named: 'selectedFriendIds'),
          shareMessage: any(named: 'shareMessage'),
        ),
      ).thenAnswer((_) async => answers.removeAt(0));

      await tester.pumpWidget(_wrap(_trigger(vm: vm)));
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Min veckomeny');
      await tester.enterText(fields.at(1), 'God och billig');
      await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
      await tester.pumpAndSettle();

      expect(find.byType(SaveMenuDialog), findsOneWidget);
      expect(find.text('Min veckomeny'), findsOneWidget);
      expect(find.text('God och billig'), findsOneWidget);
      expect(find.textContaining('Gick inte att spara'), findsOneWidget);

      // The button works again, and a save that goes through closes it.
      await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
      await tester.pumpAndSettle();
      expect(find.byType(SaveMenuDialog), findsNothing);
      expect(answers, isEmpty);
    });

    testWidgets('a cleared share message stays cleared', (tester) async {
      _useLargeSurface(tester);
      final vm = _vm();
      when(
        () => vm.saveMenuWithNameAndComment(
          any(),
          any(),
          shareWithFriends: any(named: 'shareWithFriends'),
          selectedFriendIds: any(named: 'selectedFriendIds'),
          shareMessage: any(named: 'shareMessage'),
        ),
      ).thenAnswer((_) async => true);

      await tester.pumpWidget(
        _wrap(_trigger(vm: vm, friends: [_FakeFriend('u1', 'Anna')])),
      );
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'Veckomeny');
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(2), '');
      // Ticking a friend rebuilds the dialog.
      await tester.tap(find.text('Anna'));
      await tester.pumpAndSettle();

      expect(find.text('Ta gärna en titt på min veckomeny.'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Spara'));
      await tester.pumpAndSettle();
      final sent = verify(
        () => vm.saveMenuWithNameAndComment(
          any(),
          any(),
          shareWithFriends: any(named: 'shareWithFriends'),
          selectedFriendIds: any(named: 'selectedFriendIds'),
          shareMessage: captureAny(named: 'shareMessage'),
        ),
      ).captured;
      expect(sent.single, '');
    });
  });
}
