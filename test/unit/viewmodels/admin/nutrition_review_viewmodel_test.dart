import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:butlery/models/tagging/nutrition_verdict.dart';
import 'package:butlery/services/nutrition/nutrition_review_service.dart';
import 'package:butlery/viewmodels/admin/nutrition_review_viewmodel.dart';

import '../../../test_support/ingredient_review_fixtures.dart';

Map<String, dynamic> _row(
  String id, {
  String verdict = 'ok',
  int uses = 0,
  String gPerDl = '100',
}) => {
  'id': id,
  'sig': 'sig-$id',
  'name': id,
  'kind': 'food',
  'foodId': '1',
  'food': 'Mat $id',
  'state': '-',
  'gPerDl': gPerDl,
  'units': 'st:50',
  'check': 'agent',
  'verdict': verdict,
  'uncompared': false,
  'uses': uses,
  'cmp': [],
};

NutritionReviewViewModel _vm(
  List<Map<String, dynamic>> rows,
  FakeChangeRequestRepository repo, {
  int status = 200,
}) {
  final client = MockClient(
    (_) async => http.Response(
      jsonEncode({
        'rows': rows,
        'missing': [
          {'id': 'x', 'name': 'x', 'group': 'g'},
        ],
      }),
      status,
    ),
  );
  return NutritionReviewViewModel(
    service: NutritionReviewService(httpClient: client),
    repository: repo,
  );
}

void main() {
  test('the queue lists flagged rows first, then the most used', () async {
    final vm = _vm([
      _row('a', uses: 1),
      _row('b', uses: 9),
      _row('c', verdict: 'flag', uses: 0),
      _row('d', verdict: 'flag', uses: 5),
    ], FakeChangeRequestRepository());
    await vm.load();
    expect([for (final r in vm.visible) r.id], ['d', 'c', 'b', 'a']);
    expect(vm.flaggedCount, 2);
    expect(vm.missingCount, 1);
    vm.dispose();
  });

  test('shows 40 at a time and search narrows the list', () async {
    final vm = _vm([
      for (var i = 0; i < 100; i++) _row('rad$i'),
      _row('havregryn'),
    ], FakeChangeRequestRepository());
    await vm.load();
    expect(vm.visible, hasLength(40));
    expect(vm.hasMore, isTrue);
    vm.showMore();
    expect(vm.visible, hasLength(80));
    vm.setQuery('havre');
    expect([for (final r in vm.visible) r.id], ['havregryn']);
    expect(vm.hasMore, isFalse);
    vm.dispose();
  });

  test('a failed load is an error state, not an empty list', () async {
    final vm = _vm([], FakeChangeRequestRepository(), status: 404);
    await vm.load();
    expect(vm.error, isNotNull);
    expect(vm.totalCount, 0);
    vm.dispose();
  });

  test('approve queues an ok verdict carrying the row signature', () async {
    final repo = FakeChangeRequestRepository();
    final vm = _vm([_row('a')], repo);
    await vm.load();
    expect(await vm.approve(vm.visible.single), isTrue);
    final v = repo.created.single.nutrition!;
    expect(repo.created.single.isNutrition, isTrue);
    expect(v.rowKey, 'a');
    expect(v.sig, 'sig-a');
    expect(v.action, NutritionVerdictAction.ok);
    expect(vm.queuedKeys, {'a'});
    vm.dispose();
  });

  test(
    'a wrong verdict needs a comment, cleaned of control characters',
    () async {
      final repo = FakeChangeRequestRepository();
      final vm = _vm([_row('a')], repo);
      await vm.load();
      final row = vm.visible.single;
      expect(await vm.reportWrong(row, '  \n\t '), isFalse);
      expect(repo.created, isEmpty);
      expect(await vm.reportWrong(row, '  för  hög\nvikt\u0007 '), isTrue);
      expect(repo.created.single.nutrition!.comment, 'för hög vikt');
      expect(NutritionReviewViewModel.cleanComment('x' * 900), hasLength(500));
      vm.dispose();
    },
  );

  test(
    'an edit is queued only when the server rules would accept it',
    () async {
      final repo = FakeChangeRequestRepository();
      final vm = _vm([_row('a')], repo);
      await vm.load();
      final row = vm.visible.single;
      const bad = NutritionRowEdit(
        foodId: '1',
        state: '-',
        gPerDl: '4',
        units: 'st:50',
      );
      expect(vm.editIssues(row, bad), isNotEmpty);
      expect(await vm.saveEdit(row, bad, ''), isFalse);
      const badUnit = NutritionRowEdit(
        foodId: '1',
        state: '-',
        gPerDl: '90',
        units: 'st:0',
      );
      expect(await vm.saveEdit(row, badUnit, ''), isFalse);
      const good = NutritionRowEdit(
        foodId: '2',
        state: 'ra',
        gPerDl: '90',
        units: 'st:60',
      );
      expect(vm.editIssues(row, good), isEmpty);
      expect(await vm.saveEdit(row, good, 'mätt'), isTrue);
      expect(repo.created, hasLength(1));
      expect(repo.created.single.nutrition!.edit!.toMap()['gPerDl'], '90');
      vm.dispose();
    },
  );

  test('a refused write is not marked as queued', () async {
    final repo = FakeChangeRequestRepository(failWrites: true);
    final vm = _vm([_row('a')], repo);
    await vm.load();
    expect(await vm.approve(vm.visible.single), isFalse);
    expect(vm.queuedKeys, isEmpty);
    expect(vm.error, isNotNull);
    vm.dispose();
  });

  test('syncQueued replaces the queued keys, it does not merge', () async {
    final vm = _vm([_row('a'), _row('b')], FakeChangeRequestRepository());
    await vm.load();
    vm.syncQueued(['a']);
    vm.syncQueued(['b']);
    expect(vm.queuedKeys, {'b'});
    vm.dispose();
  });

  test(
    'the filters pick flagged and disagreeing rows and reset paging',
    () async {
      final vm = _vm([
        _row('f', verdict: 'flag'),
        _row('m', verdict: 'mixed'),
        for (var i = 0; i < 60; i++) _row('ok$i'),
      ], FakeChangeRequestRepository());
      await vm.load();
      expect(vm.flaggedCount, 1);
      expect(vm.disagreeCount, 1);
      vm.setFilter(NutritionListFilter.flagged);
      expect([for (final r in vm.visible) r.id], ['f']);
      vm.setFilter(NutritionListFilter.sourcesDisagree);
      expect([for (final r in vm.visible) r.id], ['m']);
      vm.setFilter(NutritionListFilter.all);
      expect(vm.visible, hasLength(40));
      vm.showMore();
      expect(vm.visible, hasLength(62));
      vm.setFilter(NutritionListFilter.queue);
      expect(vm.visible, hasLength(40));
      vm.dispose();
    },
  );

  test('an edit without a food is refused', () async {
    final repo = FakeChangeRequestRepository();
    final vm = _vm([_row('a')], repo);
    await vm.load();
    const noFood = NutritionRowEdit(
      foodId: '',
      state: 'ra',
      gPerDl: '90',
      units: 'st:60',
    );
    expect(await vm.saveEdit(vm.visible.single, noFood, ''), isFalse);
    expect(repo.created, isEmpty);
    vm.dispose();
  });
}
