/// The "N saker väntar på dig" row on a recipe, 360 dp wide, light and dark.
///
/// The counts come from RecipeWaitingCount, so the three-things picture is
/// the row an owner with one suggestion, one open share request and one
/// unread comment actually sees. Whether the row is absent at zero is
/// covered by test/widget/recipe/recipe_waiting_row_test.dart: an empty
/// frame would only be a blank PNG.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_count.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';

import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

const _boundary = ValueKey('recipe-waiting-row-boundary');
final _seen = DateTime(2026, 9, 24, 12);

int _oneThing() => RecipeWaitingCount.of(
  suggestions: 1,
  shareRequestPending: false,
  comments: const [],
  ownUserId: 'owner',
  lastSeen: _seen,
);

int _threeKinds() => RecipeWaitingCount.of(
  suggestions: 1,
  shareRequestPending: true,
  comments: [
    RecipeComment(
      id: 'c1',
      recipeId: 'r1',
      authorId: 'friend',
      authorDisplayName: 'Anna',
      text: 'Gjorde den igår, supergott!',
      createdAt: _seen.add(const Duration(hours: 2)),
    ),
  ],
  ownUserId: 'owner',
  lastSeen: _seen,
);

void main() {
  refuseUpdateOffLinux();

  setUpAll(loadGoldenFonts);

  final states = <String, int Function()>{
    'recipe_waiting_row_1': _oneThing,
    'recipe_waiting_row_3': _threeKinds,
  };

  test(
    'the three-kinds state counts a suggestion, a request and a comment',
    () {
      expect(_oneThing(), 1);
      expect(_threeKinds(), 3);
    },
  );

  for (final entry in states.entries) {
    for (final mode in [Brightness.light, Brightness.dark]) {
      final modeName = mode == Brightness.dark ? 'dark' : 'light';
      testWidgets(
        '${entry.key} ($modeName)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 120);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });
          await tester.pumpWidget(
            stateApp(
              mode: mode,
              home: Builder(
                builder: (context) => Scaffold(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: RepaintBoundary(
                      key: _boundary,
                      child: SizedBox(
                        width: 360,
                        child: RecipeWaitingRow(
                          count: entry.value(),
                          onTap: () {},
                          people: const [
                            RecipeWaitingPerson(name: 'Mia'),
                            RecipeWaitingPerson(name: 'Per'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(RecipeWaitingRow.rowKey), findsOneWidget);

          if (linuxGoldensCompareHere) {
            await expectScreenGolden(
              'goldens/${entry.key}_$modeName.png',
              of: find.byKey(_boundary),
            );
          }
        },
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    }
  }
}
