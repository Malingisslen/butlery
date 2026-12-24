/// Goldens for the tagging sheets (BUT-2483): "Hantera taggar", the reason
/// behind a status and "Säg vad varan är", light and dark on a 360 dp phone,
/// each opened through its public opener.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tag_override_draft.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/tagging/household_answer_sheet.dart';
import 'package:butlery/widgets/tagging/tag_editor_sheet.dart';
import 'package:butlery/widgets/tagging/tag_editor_status_card.dart';
import 'package:butlery/widgets/tagging/tag_result_display/tag_decision_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/factories/user_profile_factory.dart';
import '../../infrastructure/helpers/fake_household_meanings.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockProfile extends Mock implements OwnProfileReader {}

final _now = DateTime(2025, 3, 12, 10);

final _recipe = RecipeFactory.build(id: 'r1', title: 'Kycklinggryta').copyWith(
  tagResult: TagResult(
    tags: const {'kyckling', 'gryta'},
    allergenStatus: const {'mjölk': TriState.contains},
    dietaryStatus: const {'vegansk': TriState.free},
    coverage: 1,
    generatedAt: DateTime(2025),
    generatorVersion: kTagGeneratorVersion,
    decisions: const [],
  ),
);

/// What one picture opens, and how the open sheet is then worked.
class _Shot {
  const _Shot(this.name, this.open, {this.reach});

  final String name;
  final void Function(BuildContext context) open;
  final Future<void> Function(WidgetTester tester)? reach;
}

final _shots = <_Shot>[
  _Shot('ark_hantera_taggar', _openEditor),
  _Shot('ark_hantera_taggar_val', _openEditor, reach: _openMilkRow),
  _Shot(
    'ark_varfor',
    (context) => showTagDecisionSheet(
      context,
      const TagDecision(
        type: 'allergen',
        key: 'mjölk',
        result: TriState.contains,
        reason: 'Receptet har en ingrediens med mjölk.',
        triggeringIngredients: ['vispgrädde', 'smör'],
      ),
    ),
  ),
  const _Shot('ark_vad_ar', _openAnswer),
];

void _openEditor(BuildContext context) =>
    unawaited(TagEditorSheet.show(context, _recipe));

Future<void> _openMilkRow(WidgetTester tester) async {
  final row = find.byKey(
    TagEditorStatusCard.rowKey(ChoiceKeyKind.allergen, 'mjölk'),
  );
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  final choices = find.byType(ButleryRadioRow<StatusChoice>);
  expect(choices, findsNWidgets(3));
  await tester.ensureVisible(choices.last);
}

void _openAnswer(BuildContext context) {
  final service = FakeHouseholdMeanings(
    unknown: {'sambal badjak'},
    foods: [
      food('sambal oelek'),
      food('sambal med räkor', properties: {'crustacean'}),
      food('sambal med sojasås', properties: {'soy'}),
    ],
  );
  final viewModel = HouseholdAnswersViewModel(
    lines: const ['1 msk sambal badjak'],
    service: service,
    search: (query) async => [
      for (final f in service.foods)
        if (f.swedish.contains(query)) f,
    ],
    isAdult: () => true,
  );
  addTearDown(viewModel.dispose);
  unawaited(
    askWhatFoodIs(
      context,
      viewModel: viewModel,
      line: const AnswerableLine(
        rawLine: '1 msk sambal badjak',
        key: 'sambal badjak',
        name: 'sambal badjak',
        holds: [],
        current: null,
      ),
    ),
  );
}

void main() {
  refuseUpdateOffLinux();

  setUpAll(loadGoldenFonts);

  for (final shot in _shots) {
    for (final mode in [Brightness.light, Brightness.dark]) {
      final modeName = mode == Brightness.dark ? 'dark' : 'light';
      testWidgets(
        '${shot.name} ($modeName)',
        (tester) => withClock(Clock.fixed(_now), () async {
          setStateSurface(tester);
          final environment = await StateEnvironment.setUp(online: true);
          addTearDown(environment.tearDown);
          final profile = _MockProfile();
          when(() => profile.currentUserProfile).thenReturn(
            UserProfileFactory.build(uid: 'u', displayName: 'Test').copyWith(
              allergenPreferences: const UserAllergenPreferences(
                trackedAllergens: {'mjölk', 'gluten'},
                trackedDietary: {'vegansk'},
              ),
            ),
          );
          TestServiceLocator.registerMock<OwnProfileReader>(profile);

          late BuildContext page;
          await tester.pumpWidget(
            stateApp(
              mode: mode,
              home: Scaffold(
                backgroundColor: themeFor(mode).colorScheme.surface,
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(AppDimensions.space16),
                    child: Builder(
                      builder: (context) {
                        page = context;
                        return const SizedBox.expand();
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
          shot.open(page);
          await tester.pumpAndSettle();
          await shot.reach?.call(tester);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          if (linuxGoldensCompareHere) {
            await expectScreenGolden('goldens/${shot.name}_$modeName.png');
          }
        }),
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    }
  }
}
