import 'package:clock/clock.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';

/// The user's fridge and freezer boxes (BUT-2486, part 5). Lunch takes are
/// written with the week they belong to (`WeeklyMenuPlanService.saveRevision`),
/// not here.
class MealBoxService extends BaseService {
  final MealBoxRepository _repository;

  MealBoxService({required MealBoxRepository repository})
    : _repository = repository;

  /// How long an empty box is kept, so a correction can still be undone.
  static const Duration emptyBoxGrace = Duration(days: 30);

  @override
  String get serviceName => 'MealBoxService';

  /// The boxes, with lunches already past folded into the count. A box left
  /// empty for [emptyBoxGrace] is deleted. Tidying failures are logged and
  /// never cost the list; a box another phone deleted meanwhile is left out.
  Future<List<MealBox>> list() async {
    final boxes = await executeServiceOperation<List<MealBox>>(
      () => _repository.list(),
      operationName: 'list',
    );
    if (boxes == null) throw StateError('MealBoxService.list failed');
    final today = clock.now();
    final shown = <MealBox>[];
    for (final box in boxes) {
      final tidied = await _tidy(box, today);
      if (tidied != null) shown.add(tidied);
    }
    return shown;
  }

  Future<MealBox?> _tidy(MealBox box, DateTime today) async {
    try {
      return await _repository.tidy(
        box,
        today: today,
        emptyGrace: emptyBoxGrace,
      );
    } catch (e, stack) {
      AppLogger.error('Meal box tidy failed', e, serviceName, stack);
      return box;
    }
  }

  /// Stores [box] and returns its id. A blank title is refused before
  /// anything is written, so the view can ask for a name.
  Future<String> add(MealBox box) async {
    if (box.recipeTitle.trim().isEmpty) {
      throw ArgumentError.value(box.recipeTitle, 'recipeTitle', 'blank');
    }
    final id = await executeServiceOperation<String>(
      () => _repository.add(box),
      operationName: 'add',
    );
    if (id == null) throw StateError('MealBoxService.add failed');
    return id;
  }

  Future<void> setCount(String id, int count) => _write(
    () => _repository.setCount(id, count),
    operationName: 'setCount',
  );

  /// Sets what is left of [box] to [remaining] by stepping the stored count
  /// by the difference, so a household's two phones stepping at once both
  /// count. The stored count also holds the boxes planned lunches take.
  Future<void> setRemaining(MealBox box, int remaining) {
    final target = remaining.clamp(0, MealBox.maxCount - box.taken);
    final delta = target - box.remaining;
    if (delta == 0) return Future.value();
    return _write(
      () => _repository.adjustCount(box.id, delta),
      operationName: 'setRemaining',
    );
  }

  Future<void> remove(String id) =>
      _write(() => _repository.delete(id), operationName: 'remove');

  /// Puts back a box [remove] deleted, its planned lunches included.
  Future<void> restore(MealBox box) =>
      _writeKeepingChange(() => _repository.restore(box), 'restore');

  /// The day the food was cooked or frozen. Not after today.
  Future<void> setStoredOn(String id, DateTime storedOn) async {
    if (storedOn.isAfter(clock.now())) {
      throw ArgumentError.value(storedOn, 'storedOn', 'in the future');
    }
    await _write(
      () => _repository.setStoredOn(id, storedOn),
      operationName: 'setStoredOn',
    );
  }

  /// Moves what is left of [box] to the other place, dated today, and returns
  /// the new box's id. Lunches already planned keep taking from [box], whose
  /// place and date they carry.
  Future<String> move(MealBox box, MealBoxLocation to) async {
    if (box.remaining < 1 || box.location == to) {
      throw ArgumentError.value(box.id, 'box', 'nothing to move');
    }
    final id = await executeServiceOperation<String>(
      () => _repository.move(box, to, clock.now()),
      operationName: 'move',
    );
    if (id == null) throw StateError('MealBoxService.move failed');
    return id;
  }

  Future<void> undoMove(MealBox original, String movedId) =>
      _writeKeepingChange(
        () => _repository.undoMove(original, movedId),
        'undoMove',
      );

  /// [_write] for an undo: [MealBoxChangedByOtherException] reaches the caller
  /// as itself, since the base service would turn it into a plain failure.
  Future<void> _writeKeepingChange(
    Future<void> Function() operation,
    String operationName,
  ) async {
    var changedByOther = false;
    await _write(() async {
      try {
        await operation();
      } on MealBoxChangedByOtherException {
        changedByOther = true;
      }
    }, operationName: operationName);
    if (changedByOther) throw const MealBoxChangedByOtherException();
  }

  /// A void operation whose failure reaches the caller; the base service
  /// would otherwise answer a refused write and a done one alike.
  Future<void> _write(
    Future<void> Function() operation, {
    required String operationName,
  }) async {
    final done = await executeServiceOperation<bool>(() async {
      await operation();
      return true;
    }, operationName: operationName);
    if (done != true) throw StateError('MealBoxService.$operationName failed');
  }

  /// Boxes the list shows: one with nothing left and no lunch planned from it
  /// is hidden (a lunch given back can recreate an emptied box).
  static List<MealBox> shown(List<MealBox> boxes) => [
    for (final box in boxes)
      if (box.count > 0 || box.takes.isNotEmpty) box,
  ];
}
