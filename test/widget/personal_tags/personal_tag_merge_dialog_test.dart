// The merge sheet on the personal-tags screen: the user keeps ONE of the
// selected tags and every other selected tag is merged into it. Picking is a
// choice, so it is a sheet (regel 72).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tags/personal_tag_selection_manager.dart';
import 'package:butlery/views/personal_tags/personal_tag_bulk_dialogs.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

class _MockTagViewModel extends Mock implements PersonalTagViewModel {}

void main() {
  late _MockTagViewModel viewModel;
  late PersonalTagSelectionManager selection;

  final now = DateTime(2026, 10, 17);
  final tags = [
    for (final (id, name) in [('a', 'Vardag'), ('b', 'Fest'), ('c', 'Snabbt')])
      PersonalTag(id: id, name: name, createdAt: now, updatedAt: now),
  ];

  setUp(() {
    viewModel = _MockTagViewModel();
    selection = PersonalTagSelectionManager()..enterSelection('a');
    when(
      () => viewModel.mergeTagsInto(any(), any()),
    ).thenAnswer((_) async => 2);
    when(() => viewModel.loadTagStatistics()).thenAnswer((_) async {});
  });

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PersonalTagViewModel>.value(value: viewModel),
          ChangeNotifierProvider<PersonalTagSelectionManager>.value(
            value: selection,
          ),
        ],
        child: createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  PersonalTagBulkDialogs.showMergeSheet(context, tags),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('merges the other tags into the one the user keeps and leaves '
      'selection mode', (tester) async {
    await openSheet(tester);

    await tester.tap(find.byKey(const ValueKey('merge-keep-b')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slå ihop'));
    await tester.pumpAndSettle();

    verify(() => viewModel.mergeTagsInto('b', ['a', 'c'])).called(1);
    expect(selection.isSelectionMode, isFalse);
    expect(find.text('Slå ihop taggar'), findsNothing);
  });

  testWidgets('keeps the first tag by default', (tester) async {
    await openSheet(tester);

    await tester.tap(find.text('Slå ihop'));
    await tester.pumpAndSettle();

    verify(() => viewModel.mergeTagsInto('a', ['b', 'c'])).called(1);
  });

  testWidgets('opens as a sheet with the title, every tag and the button', (
    tester,
  ) async {
    await openSheet(tester);

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Slå ihop taggar'), findsOneWidget);
    for (final tag in tags) {
      expect(find.byKey(ValueKey('merge-keep-${tag.id}')), findsOneWidget);
    }
    expect(find.text('Slå ihop'), findsOneWidget);
  });

  testWidgets('fits at 320 dp and 200 % text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await openSheet(tester);

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Slå ihop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slå ihop'));
    await tester.pumpAndSettle();
    verify(() => viewModel.mergeTagsInto('a', ['b', 'c'])).called(1);
  });

  testWidgets('the close button does nothing while the merge is running, and '
      'the sheet closes once it is done', (tester) async {
    final merging = Completer<int>();
    when(
      () => viewModel.mergeTagsInto(any(), any()),
    ).thenAnswer((_) => merging.future);
    await openSheet(tester);

    await tester.tap(find.text('Slå ihop'));
    // The spinner animates for as long as the merge is held.
    await tester.pump();

    await tester.tap(find.byTooltip('Stäng'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Slå ihop taggar'), findsOneWidget);

    merging.complete(2);
    await tester.pumpAndSettle();
    expect(find.text('Slå ihop taggar'), findsNothing);
  });

  testWidgets('the close button shuts the sheet without merging', (
    tester,
  ) async {
    await openSheet(tester);

    await tester.tap(find.byTooltip('Stäng'));
    await tester.pumpAndSettle();

    verifyNever(() => viewModel.mergeTagsInto(any(), any()));
    expect(selection.isSelectionMode, isTrue);
    expect(find.text('Slå ihop taggar'), findsNothing);
  });
}
