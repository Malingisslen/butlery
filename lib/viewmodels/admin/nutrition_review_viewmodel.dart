import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/tagging/ingredient_change_request.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/models/tagging/nutrition_verdict.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_change_request_repository.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_review_service.dart';
import 'package:butlery/services/nutrition/nutrition_row_rules.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// Which part of the list the Näring tab shows.
enum NutritionListFilter {
  /// Flagged rows first, then the most used, then the rest.
  queue,
  flagged,
  sourcesDisagree,
  all,
}

/// The admin's Näring tab: the review file, the Livsmedelsverket check
/// weights, and the verdicts queued for the next pull request. The file is
/// read once per visit; nothing here streams.
class NutritionReviewViewModel extends BaseViewModel {
  NutritionReviewViewModel({
    NutritionReviewService? service,
    IngredientChangeRequestRepository? repository,
    NutritionService? nutritionService,
  }) : _service =
           service ??
           NutritionReviewService(
             firestore: ServiceLocator.get<FirestoreRepository>(),
           ),
       _repository =
           repository ??
           ServiceLocator.get<IngredientChangeRequestRepository>(),
       _nutrition = nutritionService;

  static const pageSize = 40;

  /// The longest comment the rules accept.
  static const maxComment = 500;

  final NutritionReviewService _service;
  final IngredientChangeRequestRepository _repository;
  final NutritionService? _nutrition;

  List<NutritionReviewRow> _rows = const [];
  List<NutritionReviewRow> _queueOrder = const [];
  Map<String, NutritionLvRef> _lv = const {};
  int _missingCount = 0;
  bool _lvFailed = false;
  String _query = '';
  NutritionListFilter _filter = NutritionListFilter.queue;
  int _limit = pageSize;
  final Set<String> _queuedKeys = {};

  int get totalCount => _rows.length;
  int get missingCount => _missingCount;
  bool get lvFailed => _lvFailed;
  String get query => _query;
  NutritionListFilter get filter => _filter;
  NutritionLvRef? lvFor(NutritionReviewRow row) => _lv[row.id];

  int get flaggedCount => _rows.where((r) => r.isFlagged).length;
  int get disagreeCount =>
      _rows.where((r) => r.verdict == NutritionRowVerdict.mixed).length;

  /// Row keys with a verdict waiting in the queue, this visit's plus the
  /// ones the proposals stream reports through [syncQueued].
  Set<String> get queuedKeys => Set.unmodifiable(_queuedKeys);

  void syncQueued(Iterable<String> keys) {
    _queuedKeys
      ..clear()
      ..addAll(keys);
    notifyListeners();
  }

  List<NutritionReviewRow> get _matching {
    final base = switch (_filter) {
      NutritionListFilter.queue => _queueOrder,
      NutritionListFilter.flagged => [
        for (final r in _rows)
          if (r.isFlagged) r,
      ],
      NutritionListFilter.sourcesDisagree => [
        for (final r in _rows)
          if (r.verdict == NutritionRowVerdict.mixed) r,
      ],
      NutritionListFilter.all => _rows,
    };
    final words = NutritionKey.lookupKey(
      _query,
    ).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return base;
    return [
      for (final r in base)
        if (_matches(r, words)) r,
    ];
  }

  static bool _matches(NutritionReviewRow r, List<String> words) {
    final hay = NutritionKey.lookupKey('${r.name} ${r.extraNames} ${r.food}');
    return words.every(hay.contains);
  }

  int get matchCount => _matching.length;

  /// The rows on screen: [pageSize] at a time.
  List<NutritionReviewRow> get visible => _matching.take(_limit).toList();

  bool get hasMore => _matching.length > _limit;

  void showMore() {
    _limit += pageSize;
    notifyListeners();
  }

  void setQuery(String value) {
    _query = value;
    _limit = pageSize;
    notifyListeners();
  }

  void setFilter(NutritionListFilter value) {
    if (_filter == value) return;
    _filter = value;
    _limit = pageSize;
    notifyListeners();
  }

  Future<void> load() async {
    if (isLoading) return;
    await executeAsyncVoid(() async {
      final data = await _service.loadReview();
      _rows = data.rows;
      _missingCount = data.missing.length;
      _queueOrder = _ordered(data.rows);
      _limit = pageSize;
      try {
        _lv = await _service.loadLvRefs();
        _lvFailed = false;
      } catch (_) {
        _lv = const {};
        _lvFailed = true;
      }
      notifyListeners();
    }, errorPrefix: AppLocale.current.adminNutritionLoadFailed);
  }

  // Flagged first, then the most used in recipes, then the rest by name.
  static List<NutritionReviewRow> _ordered(List<NutritionReviewRow> rows) {
    final list = [...rows];
    int rank(NutritionReviewRow r) => r.isFlagged ? 0 : 1;
    list.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      final byUses = b.uses.compareTo(a.uses);
      return byUses != 0 ? byUses : a.name.compareTo(b.name);
    });
    return list;
  }

  /// The comment as it is sent: control characters out, trimmed, cut to
  /// [maxComment].
  static String cleanComment(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ')
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trim();
    return cleaned.length > maxComment
        ? cleaned.substring(0, maxComment)
        : cleaned;
  }

  /// Foods the "Ändra" form can switch to, by the app's own search.
  Future<List<NutritionFood>> searchFoods(String query) async {
    final service = _nutrition ?? ServiceLocator.get<NutritionService>();
    final table = await service.table();
    return table.search(query);
  }

  Future<bool> approve(NutritionReviewRow row) => _queue(
    NutritionVerdict(
      rowKey: row.id,
      sig: row.sig,
      action: NutritionVerdictAction.ok,
    ),
  );

  /// A "Fel" verdict needs a comment that says what is wrong.
  Future<bool> reportWrong(NutritionReviewRow row, String comment) {
    final clean = cleanComment(comment);
    if (clean.isEmpty) return Future.value(false);
    return _queue(
      NutritionVerdict(
        rowKey: row.id,
        sig: row.sig,
        action: NutritionVerdictAction.wrong,
        comment: clean,
      ),
    );
  }

  /// The cells that fail the same rules the server applies; empty means the
  /// edit may be queued.
  List<NutritionRowIssue> editIssues(
    NutritionReviewRow row,
    NutritionRowEdit edit,
  ) =>
      // The rules take CSV cells by column name, as the server and the table
      // builder do, so one rule set answers for all three.
      NutritionRowRules.check({
        'kind': row.kind,
        'state': edit.state,
        'check': row.check,
        'g_per_dl': edit.gPerDl,
        'units': edit.units,
      });

  Future<bool> saveEdit(
    NutritionReviewRow row,
    NutritionRowEdit edit,
    String comment,
  ) {
    if (editIssues(row, edit).isNotEmpty || edit.foodId.isEmpty) {
      return Future.value(false);
    }
    return _queue(
      NutritionVerdict(
        rowKey: row.id,
        sig: row.sig,
        action: NutritionVerdictAction.edit,
        comment: cleanComment(comment),
        edit: edit,
      ),
    );
  }

  Future<bool> _queue(NutritionVerdict verdict) async {
    final ok = await executeAsyncVoid(
      () async {
        await _repository.create(
          IngredientChangeRequest.nutritionVerdict(nutrition: verdict),
        );
      },
      errorPrefix: AppLocale.current.adminNutritionQueueFailed,
    );
    if (ok) {
      _queuedKeys.add(verdict.rowKey);
      notifyListeners();
    }
    return ok;
  }
}
