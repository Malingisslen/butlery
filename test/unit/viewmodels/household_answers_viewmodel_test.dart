// The lines the household can say what they are, and what happens to an answer
// that could not be stored (BUT-2483).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/viewmodels/household_answers_viewmodel.dart';

import '../../infrastructure/helpers/fake_household_meanings.dart';

void main() {
  final soy = food('sojasås', properties: {'soy'});
  final sambal = food('sambal oelek');
  final gone = food('sambal manis', status: 'deleted');
  late FakeHouseholdMeanings service;

  setUp(
    () => service = FakeHouseholdMeanings(
      unknown: {'sambal badjak', 'garam'},
      foods: [soy, sambal, gone],
    ),
  );

  HouseholdAnswersViewModel viewModel({
    List<String> lines = const [
      '3 dl jasminris',
      '1 msk sambal badjak',
      '2 tsk sambal badjak',
      '1 tsk garam',
    ],
    bool adult = true,
  }) {
    final vm = HouseholdAnswersViewModel(
      lines: lines,
      service: service,
      search: (query) async => [
        for (final f in service.foods)
          if (f.swedish.contains(query)) f,
      ],
      isAdult: () => adult,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  test('each unknown food once, and none the app knows', () async {
    final vm = viewModel();
    expect(vm.isRead, isFalse);
    await vm.load();
    expect(vm.isRead, isTrue);
    expect(vm.lines.map((l) => l.name), ['sambal badjak', 'garam']);
    expect(vm.lineFor('5 dl sambal badjak')?.name, 'sambal badjak');
    expect(vm.lineFor('jasminris'), isNull);
  });

  test('suggests foods that share a word, never one that is gone', () async {
    final vm = viewModel();
    await vm.load();
    expect(await vm.suggestions(vm.lines.first), [sambal]);
    expect(await vm.suggestions(vm.lines.last), isEmpty);
  });

  test('an answer is stored, shown and can be taken away', () async {
    final vm = viewModel();
    await vm.load();
    expect(await vm.answer(vm.lines.first, soy), isNull);
    expect(vm.lines.first.current, soy);
    expect(await vm.answer(vm.lines.first, null), isNull);
    expect(vm.lines.first.current, isNull);
    expect(service.writes.map((w) => w.$2), ['sojasås', null]);
  });

  test('the line is saving until the answer is in place', () async {
    final vm = viewModel();
    await vm.load();
    final stored = Completer<void>();
    service.onWrite = () => stored.future;
    final line = vm.lines.first;
    final done = vm.answer(line, soy);
    expect(vm.isSaving(line), isTrue);
    expect(vm.isSaving(vm.lines.last), isFalse);
    stored.complete();
    await done;
    expect(vm.isSaving(line), isFalse);
  });

  for (final (reason, adult, failure) in [
    (HouseholdMeaningFailure.offline, true, AnswerFailure.offline),
    (HouseholdMeaningFailure.full, true, AnswerFailure.full),
    (HouseholdMeaningFailure.refused, false, AnswerFailure.adultsOnly),
    (HouseholdMeaningFailure.refused, true, AnswerFailure.failed),
    (HouseholdMeaningFailure.unknown, true, AnswerFailure.failed),
  ]) {
    test('${reason.name} for ${adult ? 'an adult' : 'a teenager'} is '
        '${failure.name}, and nothing is shown as saved', () async {
      final vm = viewModel(adult: adult);
      await vm.load();
      service.failure = reason;
      expect(await vm.answer(vm.lines.first, soy), failure);
      expect(vm.lines.first.current, isNull);
      expect(vm.isSaving(vm.lines.first), isFalse);
    });
  }

  test('an answer another member gives shows without asking again', () async {
    final vm = viewModel();
    await vm.load();
    service.answers[vm.lines.first.key] = soy;
    CorrectionTrust.notifyChanged();
    await pumpEventQueue();
    expect(vm.lines.first.current, soy);
  });

  test('stored after the sheet closed, without waking it', () async {
    final vm = HouseholdAnswersViewModel(
      lines: const ['1 tsk garam'],
      service: service,
      search: (_) async => const <IngredientData>[],
      isAdult: () => true,
    );
    await vm.load();
    final line = vm.lines.single;
    vm.dispose();
    expect(await vm.answer(line, soy), isNull);
    expect(service.writes, hasLength(1));
  });

  test('only an adult may answer', () async {
    expect(viewModel().canAnswer, isTrue);
    expect(viewModel(adult: false).canAnswer, isFalse);
  });
}
