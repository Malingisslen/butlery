import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wish_store.dart';

/// Which wishes the signed-in account's weeks were built from, read back as a
/// [WeekWish] over [WeekWishStore].
class WeekWishes {
  WeekWishes({
    required String? Function() currentUserId,
    required Future<Lexicon?> Function() loadLexicon,
    WeekWishStore store = const WeekWishStore(),
  }) : _currentUserId = currentUserId,
       _loadLexicon = loadLexicon,
       _store = store;

  final String? Function() _currentUserId;
  final Future<Lexicon?> Function() _loadLexicon;
  final WeekWishStore _store;

  // Every filling of the same week adds one; the oldest go first.
  static const _maxWishes = 7;

  // What each week held before its last [record], for Ångra.
  final Map<(String, DateTime), List<String>> _before = {};

  // One store call at a time, so a read never meets a half-done record.
  Future<void> _tail = Future.value();

  Future<T> _queued<T>(Future<T> Function() step) {
    final run = _tail.then((_) => step());
    _tail = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  // For the account that asked: one that signed out while the step waited
  // writes nothing, neither in its own name nor in the next account's.
  Future<void> _queuedFor(Future<void> Function(String uid) step) {
    final uid = _currentUserId();
    return _queued(() async {
      if (uid != null && uid == _currentUserId()) await step(uid);
    });
  }

  /// What [week] was asked to be; [WeekWish.none] when that is not known.
  Future<WeekWish> of(DateTime week) => _queued(() async {
    try {
      final uid = _currentUserId();
      if (uid == null) return WeekWish.none;
      final texts = await _store.read(uid, week);
      if (texts.isEmpty) return WeekWish.none;
      return await read(texts, _loadLexicon);
    } catch (e) {
      AppLogger.warning('Week wish unreadable (${e.runtimeType})');
      return WeekWish.none;
    }
  });

  /// [wish] is what [week] was just built from. [adds] when the dishes already
  /// there were kept, so their wishes still hold. A wish that is not
  /// [undoable] stays when Ångra takes an earlier one back.
  Future<void> record(
    DateTime week,
    String wish, {
    required bool adds,
    bool undoable = true,
  }) => _queuedFor((uid) async {
    final text = wish.trim();
    final before = await _store.read(uid, week);
    final key = (uid, IsoWeekUtils.weekStartOf(week));
    if (undoable) {
      _before[key] = before;
    } else if (_before[key] case final earlier?) {
      _before[key] = [...earlier.where((w) => w != text), text];
    }
    final all = [
      if (adds) ...before.where((w) => w != text),
      if (text.isNotEmpty) text,
    ];
    await _store.write(
      uid,
      week,
      all.length > _maxWishes ? all.sublist(all.length - _maxWishes) : all,
      now: clock.now(),
    );
  });

  /// Ångra put [week] back as it was before the last [record].
  Future<void> undo(DateTime week) => _queuedFor((uid) async {
    final before = _before.remove((uid, IsoWeekUtils.weekStartOf(week)));
    if (before == null) return;
    await _store.write(uid, week, before, now: clock.now());
  });

  /// [texts] as they were typed. Not `MenuService.parsePrompt`: that cuts the
  /// dishes to the days left, and a demand goes with the dish it was on.
  static Future<WeekWish> read(
    List<String> texts,
    Future<Lexicon?> Function() loadLexicon,
  ) async {
    final lexicon = await _lexicon(loadLexicon);
    return WeekWish([
      for (final text in texts) MenuConstraintParser.parse(text, lexicon),
    ]);
  }

  // Without the Firestore overlay the code lexicon reads the wish.
  static Future<Lexicon> _lexicon(
    Future<Lexicon?> Function() loadLexicon,
  ) async {
    try {
      final loaded = await loadLexicon();
      if (loaded != null) return loaded;
    } catch (e) {
      AppLogger.warning('Week wish: lexicon unreadable (${e.runtimeType})');
    }
    return const CodeLexiconProvider().load();
  }
}
