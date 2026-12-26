import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

export 'package:butlery/repositories/interfaces/household_meaning_repository.dart'
    show HouseholdMeaningException, HouseholdMeaningFailure;

/// What an ingredient line can have answered, and what it has.
class HouseholdLineState {
  const HouseholdLineState({
    required this.key,
    required this.name,
    required this.holds,
    required this.current,
  });

  static const none = HouseholdLineState(
    key: null,
    name: null,
    holds: [],
    current: null,
  );

  /// Where the answer is stored; null when the line may not have one.
  final String? key;

  /// The whole name the answer is about, without amount and unit.
  final String? name;

  /// What the app already found on the line. It stays, whatever the answer.
  final List<IngredientData> holds;

  /// What the household says the line is now.
  final IngredientData? current;

  bool get canAnswer => key != null;
}

/// The household's answers to "what is this ingredient" (BUT-2483): follows
/// them for whoever is signed in, gives them to tagging and to the verdicts,
/// and stores a new one.
class HouseholdMeaningService extends BaseService
    implements HouseholdAnswerReader {
  HouseholdMeaningService({
    required HouseholdMeaningRepository repository,
    required IngredientRepository ingredients,
    required HomeHouseholdLookup homeHouseholdFor,
    required Future<String> Function(String userId) ensureHousehold,
    required String? Function() currentUserId,
    required Stream<String?> accountChanges,
    required IngredientLookupService? Function() lookup,
    required TaggingService? Function() tagging,
    required List<Recipe> Function() ownRecipes,
    required Future<Object?> Function(Recipe recipe) saveRecipe,
    Future<void> Function(String name, String ingredientId)? onAnswered,
  }) : _repository = repository,
       _ingredients = ingredients,
       _homeHouseholdFor = homeHouseholdFor,
       _ensureHousehold = ensureHousehold,
       _currentUserId = currentUserId,
       _accountChanges = accountChanges,
       _lookup = lookup,
       _tagging = tagging,
       _ownRecipes = ownRecipes,
       _saveRecipe = saveRecipe,
       _onAnswered = onAnswered;

  /// The most recipes tagged again for one saved answer, and for all the
  /// answers other members change while this account is signed in.
  static const int maxRetags = 100;

  static const Duration _readWait = Duration(seconds: 2);
  static const Duration _createWait = Duration(seconds: 10);

  final HouseholdMeaningRepository _repository;
  final IngredientRepository _ingredients;
  final HomeHouseholdLookup _homeHouseholdFor;
  final Future<String> Function(String userId) _ensureHousehold;
  final String? Function() _currentUserId;
  final Stream<String?> _accountChanges;
  final IngredientLookupService? Function() _lookup;
  final TaggingService? Function() _tagging;
  final List<Recipe> Function() _ownRecipes;
  final Future<Object?> Function(Recipe recipe) _saveRecipe;

  /// Told of every stored answer; never waited for and never throws.
  final Future<void> Function(String name, String ingredientId)? _onAnswered;

  StreamSubscription<String?>? _accountSub;
  StreamSubscription<List<Household>>? _householdsSub;

  /// Whose household everything below belongs to.
  String? _account;
  List<Household> _households = const [];
  Household? _active;
  Map<String, String> _ids = const {};
  Map<String, IngredientData> _live = const {};
  Map<String, String> _stamps = const {};
  Completer<void> _read = Completer<void>();
  int _othersRetagsLeft = maxRetags;

  // Raised when the account's answers are dropped, so a lookup started for the
  // account before does not land in this one's.
  int _generation = 0;
  bool _hasSnapshot = false;
  final Set<String> _writing = {};
  Future<void> _resolveQueue = Future.value();
  Future<void> _retagQueue = Future.value();

  @override
  String get serviceName => 'HouseholdMeaningService';

  @override
  Future<void> onInitialize() async {
    HouseholdAnswers.readAs(this);
    _follow(_currentUserId());
    _accountSub = _accountChanges.listen(_follow);
  }

  bool get _isCurrentAccount =>
      _account != null && _account == _currentUserId();

  @override
  String? currentStamp(String key) => _isCurrentAccount ? _stamps[key] : null;

  /// What tagging reads the recipe's unknown lines as, by line key. Waits a
  /// moment for the first read, then answers with what there is, so a recipe
  /// is never held up by it.
  Future<Map<String, IngredientData>> meaningsForTagging() async {
    if (!_isCurrentAccount) return const {};
    await _firstRead();
    if (!_isCurrentAccount || _ids.isEmpty) return const {};
    // Again each time: the registry refreshes itself while the app is open.
    await _resolve();
    return _isCurrentAccount ? _live : const {};
  }

  /// The check the retagging scheduler asks each recipe, or null while the
  /// answers are not read: then nothing can be compared.
  Future<Future<bool> Function(Recipe recipe)?> answerCheck() async {
    if (!_isCurrentAccount) return null;
    await _firstRead();
    return _isCurrentAccount && _read.isCompleted ? answersDiffer : null;
  }

  /// Whether [recipe] was tagged with other answers than its lines have now.
  /// A recipe with no unknown line and no household reading is not parsed.
  Future<bool> answersDiffer(Recipe recipe) async {
    final result = recipe.tagResult;
    if (result == null || !_isCurrentAccount || !_read.isCompleted) {
      return false;
    }
    final stored = result.household?.answers ?? const <String, String>{};
    if (stored.isEmpty &&
        (_stamps.isEmpty || result.unknownIngredients.isEmpty)) {
      return false;
    }
    final lines = recipe.core.ingredients;
    if (!lines.any((l) => _stamps.containsKey(HouseholdMeaningKey.of(l)))) {
      return stored.isNotEmpty;
    }
    // Through the lookup tagging uses, so a line that has an answer the
    // registry has since outgrown does not ask for retagging for ever.
    final lookup = _lookup();
    if (lookup == null) return false;
    final read = await lookup.lookupFromRaw(
      lines,
      userId: _account,
      meanings: _live,
    );
    return !mapEquals(stored, read.household?.answers ?? const {});
  }

  /// Whether [rawLine] may have an answer, and the one it has.
  Future<HouseholdLineState> lineState(String rawLine) async {
    final lookup = _lookup();
    if (lookup == null || HouseholdMeaningKey.of(rawLine) == null) {
      return HouseholdLineState.none;
    }
    final read = await lookup.lookupFromRaw([rawLine], userId: _account);
    final line = read.lines.singleOrNull;
    final key = line?.answerKey;
    if (line == null || key == null) return HouseholdLineState.none;
    return HouseholdLineState(
      key: key,
      name: HouseholdMeaningKey.nameIn(rawLine),
      holds: line.ingredients,
      current: _isCurrentAccount ? _live[key] : null,
    );
  }

  /// Stores that [rawLine] is [ingredientId], for the whole household, and
  /// tags the person's own recipes with that line again. Returns how many
  /// were tagged. Throws [HouseholdMeaningException] when the answer was not
  /// stored; a failed retagging does not, since the answer stands and the
  /// scheduler finds the recipes later.
  Future<int> saveAnswer({
    required String rawLine,
    required String ingredientId,
  }) => _typed('saveHouseholdAnswer', (account) async {
    final HouseholdLineState(:key, :name) = await lineState(rawLine);
    if (key == null) {
      throw const HouseholdMeaningException(
        HouseholdMeaningFailure.notAnswerable,
      );
    }
    if (await _inRegistry(ingredientId) == null) {
      throw const HouseholdMeaningException(HouseholdMeaningFailure.refused);
    }
    final retagged = await _store(account, key, ingredientId);
    // Another account can have signed in while the recipes were retagged.
    if (name != null && _account == account && _isCurrentAccount) {
      unawaited(_onAnswered?.call(name, ingredientId));
    }
    return retagged;
  });

  /// Takes the household's answer for [rawLine] away; otherwise as
  /// [saveAnswer]. Allowed for a line the registry knows by now.
  Future<int> removeAnswer(String rawLine) =>
      _typed('removeHouseholdAnswer', (account) async {
        final key = HouseholdMeaningKey.of(rawLine);
        if (key == null) {
          throw const HouseholdMeaningException(
            HouseholdMeaningFailure.notAnswerable,
          );
        }
        return _store(account, key, null);
      });

  /// The person's "Mitt hem" is another household than before.
  void homeHouseholdChanged() {
    if (_isCurrentAccount && _read.isCompleted) unawaited(_take(_households));
  }

  /// Completes when the retagging asked for so far is done.
  Future<void> get retaggingDone => _retagQueue;

  /// The answer goes to the household of whoever gave it, or nowhere: signing
  /// out and in as someone else while it is on its way refuses it.
  void _refuseUnlessStill(String account) {
    if (_account != account || !_isCurrentAccount) {
      throw const HouseholdMeaningException(HouseholdMeaningFailure.refused);
    }
  }

  Future<int> _store(String account, String key, String? ingredientId) async {
    _refuseUnlessStill(account);
    _writing.add(key);
    try {
      final householdId = _active?.id ?? await _householdFor(account);
      _refuseUnlessStill(account);
      await _repository.setMeaning(
        householdId: householdId,
        key: key,
        ingredientId: ingredientId,
      );
      if (_account != account) return 0;
      _follows({
        for (final e in _ids.entries)
          if (e.key != key) e.key: e.value,
        key: ?ingredientId,
      });
      await _resolve();
      return await _retag({key}, maxRetags);
    } finally {
      _writing.remove(key);
    }
  }

  /// Asked of the server first: offline an empty cache looks like having no
  /// household, and a second one would be made.
  Future<String> _householdFor(String account) async {
    final stored = Household.pickActive(
      await _repository.readForUserFromServer(account),
      account,
      homeHouseholdId: _homeHouseholdFor(account),
    );
    if (stored != null) return stored.id;
    try {
      return await _ensureHousehold(account).timeout(_createWait);
    } on TimeoutException {
      throw const HouseholdMeaningException(HouseholdMeaningFailure.offline);
    }
  }

  Future<int> _typed(
    String name,
    Future<int> Function(String account) op,
  ) async {
    final account = _account;
    if (account == null) {
      throw const HouseholdMeaningException(HouseholdMeaningFailure.refused);
    }
    HouseholdMeaningException? failure;
    final retagged = await executeServiceOperation<int>(() async {
      try {
        return await op(account);
      } on HouseholdMeaningException catch (e) {
        failure = e;
        return 0;
      }
    }, operationName: name);
    if (failure case final failure?) throw failure;
    if (retagged == null) {
      throw const HouseholdMeaningException(HouseholdMeaningFailure.unknown);
    }
    return retagged;
  }

  Future<void> _firstRead() =>
      _read.future.timeout(_readWait, onTimeout: () {});

  Future<IngredientData?> _inRegistry(String id) async {
    final found = await _ingredients.getById(id);
    return found == null || found.status == 'deleted' ? null : found;
  }

  void _follow(String? userId) {
    if (userId == _account && _householdsSub != null) return;
    unawaited(_householdsSub?.cancel());
    _householdsSub = null;
    _account = userId;
    _forget();
    if (userId == null) return;
    _householdsSub = _repository
        .watchForUser(userId)
        .listen(
          (households) {
            if (_account == userId) unawaited(_take(households));
          },
          onError: (Object e) {
            AppLogger.warning('Household answers not read (${e.runtimeType})');
            if (_account != userId) return;
            // An error ends the stream; the next account event reads again.
            _householdsSub = null;
            _forget();
          },
        );
  }

  void _forget() {
    _generation++;
    _hasSnapshot = false;
    _households = const [];
    _active = null;
    _ids = const {};
    _live = const {};
    _stamps = const {};
    _read = Completer<void>();
    _othersRetagsLeft = maxRetags;
    CorrectionTrust.notifyChanged();
  }

  Future<void> _take(List<Household> households) async {
    final account = _account;
    if (account == null) return;
    _households = households;
    _active = Household.pickActive(
      households,
      account,
      homeHouseholdId: _homeHouseholdFor(account),
    );
    _hasSnapshot = true;
    final wasRead = _read.isCompleted;
    final before = _stamps;
    _follows(_active?.ingredientMeanings ?? const {});
    await _resolve();
    // At the first read the scheduler compares every recipe on its own.
    if (_account != account || !wasRead) return;
    final changed = {
      for (final key in {...before.keys, ..._stamps.keys})
        if (before[key] != _stamps[key] && !_writing.contains(key)) key,
    };
    if (changed.isEmpty) return;
    final retagged = await _retag(changed, _othersRetagsLeft);
    if (_account == account) _othersRetagsLeft -= retagged;
  }

  /// Takes [ids] as the household's answers. One that was changed or taken
  /// away stops counting here, not when the registry has been read: that read
  /// can fail, and the old answer would go on making recipes free.
  void _follows(Map<String, String> ids) {
    _ids = ids;
    final kept = {
      for (final e in _live.entries)
        if (ids[e.key] == e.value.id) e.key: e.value,
    };
    if (kept.length == _live.length) return;
    _live = kept;
    _stamps = {
      for (final e in _stamps.entries)
        if (kept.containsKey(e.key)) e.key: e.value,
    };
    CorrectionTrust.notifyChanged();
  }

  /// Reads each answered ingredient from the registry as it is now; one that
  /// is gone gives no answer. A registry that cannot be read leaves what was
  /// known, since "gone" is not what a failed read says.
  Future<void> _resolve() => _resolveQueue = _resolveQueue.then((_) async {
    final generation = _generation;
    final asked = _ids;
    final live = <String, IngredientData>{};
    try {
      for (final e in asked.entries) {
        final found = await _inRegistry(e.value);
        if (found != null) live[e.key] = found;
      }
      // The registry reads as empty when it could not be loaded.
      if (asked.isNotEmpty && live.isEmpty && await _ingredients.count() == 0) {
        return;
      }
    } catch (e) {
      AppLogger.warning('Household answers not looked up (${e.runtimeType})');
      return;
    }
    if (generation != _generation) return;
    // The answers may have changed while the registry was read.
    live.removeWhere((key, _) => _ids[key] != asked[key]);
    final stamps = {
      for (final e in live.entries) e.key: HouseholdMeaningKey.stamp(e.value),
    };
    final changed = !mapEquals(stamps, _stamps);
    _live = live;
    _stamps = stamps;
    if (_hasSnapshot && !_read.isCompleted) _read.complete();
    if (changed) CorrectionTrust.notifyChanged();
  });

  /// Tags the person's own recipes with a line under one of [keys] again, at
  /// most [limit], one round at a time.
  Future<int> _retag(Set<String> keys, int limit) {
    final account = _account;
    final done = _retagQueue.then((_) async {
      final tagging = _tagging();
      if (tagging == null || account == null || limit <= 0) return 0;
      final due = <Recipe>[];
      for (final recipe in _ownRecipes()) {
        if (_account != account || due.length >= limit) break;
        if (recipe.core.ingredients.any(
              (l) => keys.contains(HouseholdMeaningKey.of(l)),
            ) &&
            await answersDiffer(recipe)) {
          due.add(recipe);
        }
      }
      if (_account != account || due.isEmpty) return 0;
      return tagging.retagUserRecipes(
        userId: account,
        getRecipes: () async => due,
        forceRetag: true,
        current: (recipe) async {
          final now = _ownRecipe(recipe.id);
          if (now == null || identical(now, recipe)) return now;
          // An edit has already been tagged with the answers.
          return await answersDiffer(now) ? now : null;
        },
        saveRecipe: (recipe) async {
          if (_account != account) throw StateError('The account changed');
          if (_ownRecipe(recipe.id) == null) return false;
          return _saveRecipe(recipe);
        },
      );
    });
    final counted = done.catchError((Object e) {
      AppLogger.warning('Retagging after an answer failed: ${e.runtimeType}');
      return 0;
    });
    _retagQueue = counted;
    return counted;
  }

  Recipe? _ownRecipe(String id) =>
      _ownRecipes().where((r) => r.id == id).firstOrNull;

  @override
  Future<void> onDispose() async {
    await _accountSub?.cancel();
    await _householdsSub?.cancel();
    HouseholdAnswers.readAs(null);
  }
}
