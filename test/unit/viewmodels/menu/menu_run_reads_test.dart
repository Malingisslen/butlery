/// BUT-2548: what a run over two weeks reads once, and when it must ask again.
library;

import 'dart:async';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';
import 'package:flutter_test/flutter_test.dart';

final _monday = DateTime(2026, 12, 28);

WeeklyMenuPlan _week({String user = 'u', String? dish}) =>
    WeeklyMenuPlan.empty(userId: user, date: _monday).copyWith(
      entries: [
        if (dish != null)
          WeeklyMenuPlanEntry(
            id: dish,
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: dish,
            recipeTitle: dish,
          ),
      ],
    );

class _Service extends Fake implements WeeklyMenuPlanService {
  final saved = StreamController<WeekRevision>.broadcast();
  final written = StreamController<String?>.broadcast();
  WeeklyMenuPlan stored = _week(dish: 'stored');
  bool failed = false;
  int reads = 0;
  Completer<void>? hold;

  @override
  Stream<WeekRevision> get revisions => saved.stream;

  @override
  Stream<String?> get weekWrites => written.stream;

  @override
  Future<WeeklyMenuPlanRead> readWeek(DateTime date) async {
    reads++;
    final answer = WeeklyMenuPlanRead(plan: stored, readFailed: failed);
    await hold?.future;
    return answer;
  }
}

void main() {
  late _Service service;
  late MenuRunReads reads;

  setUp(() {
    service = _Service();
    reads = MenuRunReads(service);
  });

  tearDown(() => reads.dispose());

  Future<String> dish() async =>
      (await reads.week(_monday)).plan.entries.single.recipeId;

  test('a week is read once, also by callers that ask at the same time and '
      'by any day in it', () async {
    await Future.wait([reads.week(_monday), reads.week(_monday)]);
    await reads.week(DateTime(2027, 1, 3, 20));
    expect(service.reads, 1);
  });

  test('a failed read is told and asked again', () async {
    service.failed = true;
    expect((await reads.week(_monday)).readFailed, isTrue);
    service.failed = false;
    expect((await reads.week(_monday)).readFailed, isFalse);
    expect(service.reads, 2);
  });

  test('a save replaces the week, and a save taken back does too', () async {
    await reads.week(_monday);
    final next = _week(dish: 'new');
    service.saved.add((from: service.stored, to: next, takenBack: false));
    await pumpEventQueue();
    expect(await dish(), 'new');

    service.saved.add((from: next, to: service.stored, takenBack: true));
    await pumpEventQueue();
    expect(await dish(), 'stored');
    expect(service.reads, 1);
  });

  test('a save of another owner’s week of the same Monday does not', () async {
    await reads.week(_monday);
    final other = _week(user: 'other', dish: 'theirs');
    service.saved.add((from: other, to: other, takenBack: false));
    await pumpEventQueue();
    expect(await dish(), 'stored');
  });

  test('a week written by another screen is read again', () async {
    await reads.week(_monday);
    service
      ..stored = _week(dish: 'moved')
      ..written.add(service.stored.id);
    await pumpEventQueue();
    expect(await dish(), 'moved');
  });

  test('an answer that was under way at the write is not kept', () async {
    service.hold = Completer();
    final early = reads.week(_monday);
    service
      ..stored = _week(dish: 'moved')
      ..written.add(null);
    await pumpEventQueue();
    service.hold!.complete();
    await early;
    expect(await dish(), 'moved');
  });

  test('nor one that was under way at a save', () async {
    service.hold = Completer();
    final early = reads.week(_monday);
    final before = service.stored;
    service
      ..stored = _week(dish: 'new')
      ..saved.add((from: before, to: service.stored, takenBack: false));
    await pumpEventQueue();
    service.hold!.complete();
    await early;
    expect(await dish(), 'new');
  });

  test('nor when the week was asked for again before it came', () async {
    final first = service.hold = Completer();
    final early = reads.week(_monday);
    service
      ..stored = _week(dish: 'moved')
      ..written.add(null);
    await pumpEventQueue();
    final second = service.hold = Completer();
    final late = reads.week(_monday);
    first.complete();
    await early;

    final beside = reads.week(_monday);
    second.complete();
    expect((await beside).plan.entries.single.recipeId, 'moved');
    expect((await late).plan.entries.single.recipeId, 'moved');
    expect(await dish(), 'moved');
    expect(service.reads, 2);
  });

  test('the pantry is read once, and again after a failure', () async {
    var asked = 0;
    Future<Never> fails() async => throw StateError('${asked++}');
    await expectLater(reads.pantry(fails), throwsStateError);
    for (var i = 0; i < 2; i++) {
      await reads.pantry(() async {
        asked++;
        return const [];
      });
    }
    expect(asked, 2);
  });
}
