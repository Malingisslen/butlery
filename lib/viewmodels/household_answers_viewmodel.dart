import 'dart:async';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// One ingredient line the household may say what it is (BUT-2483).
class AnswerableLine {
  const AnswerableLine({
    required this.rawLine,
    required this.key,
    required this.name,
    required this.holds,
    required this.current,
  });

  final String rawLine;
  final String key;

  /// The whole name the answer is about.
  final String name;

  /// What the app already found on the line; no answer takes it away.
  final List<IngredientData> holds;

  /// What the household says it is now.
  final IngredientData? current;
}

/// Why an answer was not stored, as the person is told.
enum AnswerFailure { offline, full, adultsOnly, failed }

/// The lines of one recipe that the household can answer "what is this
/// ingredient" for, and the way to answer. "Om receptet" and "Näringsvärden"
/// each hold one over the same service, so an answer given in one is the same
/// answer in the other.
class HouseholdAnswersViewModel extends BaseViewModel {
  HouseholdAnswersViewModel({
    required List<String> lines,
    HouseholdMeaningService? service,
    Future<List<IngredientData>> Function(String query)? search,
    bool Function()? isAdult,
  }) : _rawLines = lines,
       _service = service ?? ServiceLocator.tryGet<HouseholdMeaningService>(),
       _search = search ?? _searchRegistry,
       _isAdult = isAdult ?? _isAdultAccount {
    CorrectionTrust.changes.addListener(_onAnswersChanged);
  }

  static const int maxHits = 20;
  static const int maxSuggestions = 3;

  final HouseholdMeaningService? _service;
  final Future<List<IngredientData>> Function(String query) _search;
  final bool Function() _isAdult;

  List<String> _rawLines;
  List<AnswerableLine> _lines = const [];
  final Set<String> _saving = {};
  int _round = 0;
  bool _isRead = false;

  List<AnswerableLine> get lines => _lines;

  /// Whether [lines] has been read. Until then nobody can say which unknown
  /// names have no answer to give.
  bool get isRead => _service == null || _isRead;

  /// A teenager reads the answers and gives none, as `firestore.rules` says.
  bool get canAnswer => _service != null && _isAdult();

  bool isSaving(AnswerableLine line) => _saving.contains(line.key);

  AnswerableLine? lineFor(String rawLine) {
    final key = HouseholdMeaningKey.of(rawLine);
    return key == null ? null : _lines.where((l) => l.key == key).firstOrNull;
  }

  Future<void> load() async {
    final service = _service;
    if (service == null || isDisposed) return;
    final round = ++_round;
    final found = <String, AnswerableLine>{};
    try {
      for (final raw in _rawLines) {
        final state = await service.lineState(raw);
        if (isDisposed || round != _round) return;
        final key = state.key;
        if (key == null) continue;
        found.putIfAbsent(
          key,
          () => AnswerableLine(
            rawLine: raw,
            key: key,
            name: state.name ?? raw,
            holds: state.holds,
            current: state.current,
          ),
        );
      }
    } catch (e) {
      AppLogger.warning('Answerable lines not read (${e.runtimeType})');
    }
    if (isDisposed || round != _round) return;
    _isRead = true;
    _lines = found.values.toList();
    notifyListeners();
  }

  /// The recipe was edited or tagged again while it is on screen.
  Future<void> updateLines(List<String> lines) {
    _rawLines = lines;
    return load();
  }

  void _onAnswersChanged() => unawaited(load());

  Future<List<IngredientData>> search(String query) async => [
    for (final food in await _search(query))
      if (food.status != 'deleted') food,
  ];

  /// Foods whose name shares a word with the line's.
  Future<List<IngredientData>> suggestions(AnswerableLine line) async {
    final words = line.name.split(RegExp(r'\s+')).where((w) => w.length > 2);
    final found = <String, IngredientData>{};
    for (final query in {line.name, ...words}) {
      for (final food in await search(query)) {
        if (found.length == maxSuggestions) break;
        found.putIfAbsent(food.id, () => food);
      }
    }
    return found.values.toList();
  }

  /// Stores that [line] is [food], or takes the household's answer away when
  /// it is null. Returns why it was not stored, or null when it was. Done only
  /// when the person's recipes with the line are tagged again.
  Future<AnswerFailure?> answer(
    AnswerableLine line,
    IngredientData? food,
  ) async {
    final service = _service;
    if (service == null) return AnswerFailure.failed;
    _setSaving(line, saving: true);
    try {
      if (food == null) {
        await service.removeAnswer(line.rawLine);
      } else {
        await service.saveAnswer(rawLine: line.rawLine, ingredientId: food.id);
      }
      await load();
      return null;
    } on HouseholdMeaningException catch (e) {
      return switch (e.reason) {
        HouseholdMeaningFailure.offline => AnswerFailure.offline,
        HouseholdMeaningFailure.full => AnswerFailure.full,
        HouseholdMeaningFailure.refused when !_isAdult() =>
          AnswerFailure.adultsOnly,
        _ => AnswerFailure.failed,
      };
    } catch (e) {
      AppLogger.warning('Household answer not stored (${e.runtimeType})');
      return AnswerFailure.failed;
    } finally {
      _setSaving(line, saving: false);
    }
  }

  void _setSaving(AnswerableLine line, {required bool saving}) {
    saving ? _saving.add(line.key) : _saving.remove(line.key);
    if (!isDisposed) notifyListeners();
  }

  static Future<List<IngredientData>> _searchRegistry(String query) async =>
      await ServiceLocator.tryGet<IngredientLookupService>()?.search(
        query,
        limit: maxHits,
      ) ??
      const [];

  static bool _isAdultAccount() =>
      ServiceLocator.tryGet<OwnProfileReader>()
          ?.currentUserProfile
          ?.isAccountAdult ??
      false;

  @override
  void dispose() {
    CorrectionTrust.changes.removeListener(_onAnswersChanged);
    super.dispose();
  }
}
