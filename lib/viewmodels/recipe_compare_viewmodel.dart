import 'dart:async';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/extraction/web_page_data.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/recipe/original_diff.dart';
import 'package:butlery/services/recipe/original_page_policy.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/utils/text/import_fractions.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:clock/clock.dart';

enum RereadOutcome { differences, noDifferences, failed, cancelled }

/// [changedMeanwhile]: the recipe was edited since it was compared, nothing is
/// saved and the differences are worked out anew. [otherVersionKept]: another
/// device's edit won the save, which the app's conflict notice tells of.
enum OriginalSaveOutcome { saved, failed, changedMeanwhile, otherVersionKept }

/// Puts back what an update from the original changed. False when it could not
/// be saved or when the recipe has been changed since.
typedef OriginalUndo = Future<bool> Function();

/// The recipe beside its original, and the rows taken over from it.
class RecipeCompareViewModel extends BaseViewModel {
  RecipeCompareViewModel({
    required Recipe recipe,
    required bool canEdit,
    required UnifiedRecipeService recipeService,
    required ImportManager Function() importManager,
    bool canShowPages = true,
  }) : _recipe = recipe,
       _mayEdit = canEdit && !recipe.isReadOnlyCopy,
       _service = recipeService,
       _importManager = importManager,
       _page = canShowPages
           ? OriginalPagePolicy.pageFor(recipe.sourceUrl)
           : null {
    _host = _page?.host;
  }

  static const Duration rereadTimeLimit = Duration(seconds: 45);

  final Recipe _recipe;
  final bool _mayEdit;
  final UnifiedRecipeService _service;
  final ImportManager Function() _importManager;
  final Uri? _page;
  String? _host;
  bool _pageFailed = false;

  String? _savedText;
  bool _isReadingSavedText = false;
  bool _askedForSavedText = false;

  ImportCancel? _reading;
  String? _rereadStoppedBy;
  Recipe? _original;
  Recipe? _comparedWith;
  OriginalDiff? _diff;
  final _chosen = <OriginalDifference>{};
  bool _isSaving = false;
  OriginalUndo? _undo;

  Recipe get recipe => _service.getRecipeById(_recipe.id) ?? _recipe;

  /// The web page to show, or null when the saved text stands in for it.
  Uri? get page => _pageFailed ? null : _page;
  bool get pageFailed => _pageFailed;

  /// The host of the page shown now, else the one the recipe came from.
  String? get host =>
      page == null ? Uri.tryParse(externalUrl.orEmpty())?.host : _host;

  /// Where "Öppna i webbläsaren" leads.
  String? get externalUrl =>
      isSafeExternalUrl(_recipe.sourceUrl) ? _recipe.sourceUrl : null;

  SourceArtefact? get artefact => _recipe.core.sourceArtefact;

  /// The text the recipe was read from, when it was not a page.
  String? get _ownText {
    final kept = artefact;
    if (kept == null || kept.type == SourceArtefactType.url) return null;
    final text = kept.payload.trim();
    return text.isEmpty || isSafeExternalUrl(text) ? null : text;
  }

  String? get savedText => _ownText ?? _savedText;

  /// [savedText] is the page's own, kept at the import.
  bool get savedTextIsPage => _ownText == null;
  bool get isReadingSavedText => _isReadingSavedText;

  void showHost(String host) {
    if (host == _host) return;
    _host = host;
    notifyListeners();
  }

  void pageCouldNotBeShown() {
    if (_pageFailed) return;
    _pageFailed = true;
    notifyListeners();
    unawaited(loadSavedText());
  }

  /// One read, and only when there is no page to show. The text is the owner's
  /// alone (ADR-0048), so nobody else's app asks for it.
  Future<void> loadSavedText() async {
    if (page != null || _ownText != null || !_mayEdit || _askedForSavedText) {
      return;
    }
    _askedForSavedText = true;
    _isReadingSavedText = true;
    notifyListeners();
    try {
      final text = (await _service.readSourceText(_recipe.id))?.trim();
      _savedText = text == null || text.isEmpty ? null : text;
    } catch (e) {
      AppLogger.warning('Saved page text not read: ${e.runtimeType}');
    }
    _isReadingSavedText = false;
    notifyListeners();
  }

  /// The link on the recipe goes before the one it was imported from, so that
  /// the page read is the page shown also after the owner changed the link.
  SourceArtefact? get _rereadFrom {
    final kept = artefact;
    final url = externalUrl;
    if (url == null || (kept != null && kept.type != SourceArtefactType.url)) {
      return kept;
    }
    return SourceArtefact(
      type: SourceArtefactType.url,
      payload: url,
      fetchedAt: clock.now(),
    );
  }

  bool get canReread => _mayEdit && _rereadFrom != null;
  bool get isRereading => _reading != null;

  /// Why the last [reread] failed, when the import quota stopped it.
  String? get rereadStoppedBy => _rereadStoppedBy;

  /// Reads the original anew and works out what differs. Writes nothing. A
  /// second time on the same page compares with what was already read, since
  /// every reading counts against the import quota.
  Future<RereadOutcome> reread() async {
    final from = _rereadFrom;
    if (!_mayEdit || from == null || isRereading) {
      return RereadOutcome.cancelled;
    }
    if (_original != null) return _compareNow();
    final cancel = _reading = ImportCancel();
    _rereadStoppedBy = null;
    notifyListeners();
    Recipe? original;
    try {
      final result = await cancel
          .run(
            () => _importManager().reimportFromArtefact(
              from,
              sourceUrl: _recipe.sourceUrl,
            ),
          )
          .timeout(rereadTimeLimit);
      if (result.isSuccess) original = result.recipe;
      _rereadStoppedBy = result.rateLimitDenied?.swedishMessage;
    } catch (e) {
      AppLogger.warning('Original not read again: ${e.runtimeType}');
    }
    // Stops whatever is still running after the time limit.
    cancel.cancel();
    // The reading may have opened the page unseen, and it leaves cookies too.
    unawaited(WebPageData.clear());
    if (isDisposed) return RereadOutcome.cancelled;
    _reading = null;
    if (original == null || _isPoorerReading(original)) {
      notifyListeners();
      return RereadOutcome.failed;
    }
    _original = ImportFractions.recipe(original);
    return _compareNow();
  }

  RereadOutcome _compareNow() {
    _compare(recipe);
    notifyListeners();
    return _diff!.isEmpty
        ? RereadOutcome.noDifferences
        : RereadOutcome.differences;
  }

  /// A pasted text the AI read is re-read by the rules alone, which found few
  /// or no ingredients in it then either.
  bool _isPoorerReading(Recipe original) {
    final found = original.ingredients.length;
    return found <= ImportManager.fewIngredients &&
        found < recipe.ingredients.length;
  }

  void _compare(Recipe mine) {
    _comparedWith = mine;
    _diff = OriginalDiff.between(mine, _original!);
    _chosen.clear();
  }

  /// Set once [reread] has read the original.
  OriginalDiff? get diff => _diff;

  bool isChosen(OriginalDifference difference) => _chosen.contains(difference);
  int get chosenCount => _chosen.length;
  bool get isSaving => _isSaving;

  void choose(OriginalDifference difference, {required bool chosen}) {
    if (_isSaving) return;
    chosen ? _chosen.add(difference) : _chosen.remove(difference);
    notifyListeners();
  }

  /// Set once [saveChosen] has saved.
  OriginalUndo? get undo => _undo;

  /// Takes the chosen rows into the recipe. The save marks the allergens anew.
  Future<OriginalSaveOutcome> saveChosen() async {
    final compared = _comparedWith;
    final diff = _diff;
    if (compared == null || diff == null || _chosen.isEmpty || _isSaving) {
      return OriginalSaveOutcome.failed;
    }
    final id = _recipe.id;
    final current = _service.getRecipeById(id);
    if (current == null) return OriginalSaveOutcome.failed;
    if (!RecipeContent.of(compared).matches(current)) {
      _compare(current);
      notifyListeners();
      return OriginalSaveOutcome.changedMeanwhile;
    }
    _isSaving = true;
    notifyListeners();
    final before = RecipeContent.of(current);
    final wanted = RecipeContent.of(diff.apply(_chosen));
    final saved = await _save(wanted.restoreOn(current));
    _isSaving = false;
    notifyListeners();
    if (!saved) return OriginalSaveOutcome.failed;

    final service = _service;
    final kept = service.getRecipeById(id);
    if (kept == null || !wanted.matches(kept)) {
      return OriginalSaveOutcome.otherVersionKept;
    }
    // Outlives this view model: the button is on the recipe page.
    _undo = () async {
      final now = service.getRecipeById(id);
      if (now == null || !wanted.matches(now)) return false;
      final ok = await _saveWith(service, before.restoreOn(now));
      final after = service.getRecipeById(id);
      return ok && after != null && before.matches(after);
    };
    return OriginalSaveOutcome.saved;
  }

  Future<bool> _save(Recipe recipe) => _saveWith(_service, recipe);

  static Future<bool> _saveWith(
    UnifiedRecipeService service,
    Recipe recipe,
  ) async {
    try {
      return await service.updateRecipe(recipe);
    } catch (e) {
      AppLogger.error('Update from the original failed', e);
      return false;
    }
  }

  @override
  void dispose() {
    _reading?.cancel();
    super.dispose();
  }
}
