import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu_service.dart';

/// Which wishes the signed-in account's weeks were built from, and which foods
/// were taken away from them, read back as a [WeekWish] over [WeekWishStore].
class WeekWishes {
  WeekWishes({
    required String? Function() currentUserId,
    required Future<Lexicon?> Function() loadLexicon,
    bool Function()? readsWeeks,
    WeekWishStore store = const WeekWishStore(),
  }) : _currentUserId = currentUserId,
       _loadLexicon = loadLexicon,
       _readsWeeks = readsWeeks,
       _store = store;

  final String? Function() _currentUserId;
  final Future<Lexicon?> Function() _loadLexicon;

  /// Whether the menu reads a wish for two weeks (BUT-2548), so its words are
  /// read back as they were there.
  final bool Function()? _readsWeeks;
  final WeekWishStore _store;

  // Every filling of the same week adds one; the oldest go first.
  static const _maxWishes = 7;

  // What each week held before its last [record], for Ångra.
  final Map<(String, DateTime), _Held> _before = {};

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
    var foods = const <String>{};
    try {
      final uid = _currentUserId();
      if (uid == null) return WeekWish.none;
      foods = (await _store.readFoods(uid, week)).toSet();
      final texts = await _store.read(uid, week);
      if (texts.isEmpty && foods.isEmpty) return WeekWish.none;
      return await read(
        texts,
        _loadLexicon,
        foods: foods,
        readsWeeks: _readsWeeks?.call() ?? false,
      );
    } catch (e) {
      AppLogger.warning('Week wish unreadable (${e.runtimeType})');
      return WeekWish(const [], foods: foods);
    }
  });

  /// [wish] is what [week] was just built from. [adds] when the dishes already
  /// there were kept, so their wishes still hold, and the foods taken away. A
  /// wish that is not [undoable] stays when Ångra takes an earlier one back.
  ///
  /// [foods] are taken away from [week] beside the wish. They are not counted
  /// among its wishes, so however many they are "utan nötter" stays.
  Future<void> record(
    DateTime week,
    String wish, {
    required bool adds,
    bool undoable = true,
    Set<String> foods = const {},
  }) => _queuedFor((uid) async {
    final text = wish.trim();
    final before = _Held(
      wishes: await _store.read(uid, week),
      foods: await _store.readFoods(uid, week),
    );
    final key = (uid, IsoWeekUtils.weekStartOf(week));
    if (undoable) {
      _before[key] = before;
    } else if (_before[key] case final earlier?) {
      _before[key] = earlier.and(text, foods);
    }
    final now = (adds ? before : const _Held()).and(text, foods);
    final all = now.wishes;
    await _write(
      uid,
      week,
      _Held(
        wishes: all.length > _maxWishes
            ? all.sublist(all.length - _maxWishes)
            : all,
        foods: now.foods,
      ),
    );
  });

  /// Ångra put [week] back as it was before the last [record].
  Future<void> undo(DateTime week) => _queuedFor((uid) async {
    final before = _before.remove((uid, IsoWeekUtils.weekStartOf(week)));
    if (before == null) return;
    await _write(uid, week, before);
  });

  Future<void> _write(String uid, DateTime week, _Held held) async {
    final now = clock.now();
    await _store.write(uid, week, held.wishes, now: now);
    await _store.writeFoods(uid, week, held.foods, now: now);
  }

  /// [texts] as they were typed. Not `MenuService.parsePrompt`: that cuts the
  /// dishes to the days left, and a demand goes with the dish it was on.
  static Future<WeekWish> read(
    List<String> texts,
    Future<Lexicon?> Function() loadLexicon, {
    Set<String> foods = const {},
    bool readsWeeks = false,
  }) async {
    final lexicon = await _lexicon(loadLexicon);
    return WeekWish([
      for (final text in texts)
        MenuConstraintParser.parse(text, lexicon, readsWeeks: readsWeeks),
    ], foods: foods);
  }

  /// [prompt] with the words and switches [menu] reads it with.
  static Future<WeekWish> ofPrompt(String prompt, MenuService menu) => read(
    [prompt],
    menu.loadLexicon,
    readsWeeks: menu.readsWeeks ?? false,
  );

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

/// What a week is held to: its wishes and the foods taken away from it.
class _Held {
  const _Held({this.wishes = const [], this.foods = const []});

  final List<String> wishes;
  final List<String> foods;

  _Held and(String wish, Set<String> more) => _Held(
    wishes: [...wishes.where((w) => w != wish), if (wish.isNotEmpty) wish],
    foods: {...foods, ...more}.toList(),
  );
}
