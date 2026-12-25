import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/admin/food_correction.dart';
import 'package:butlery/repositories/interfaces/food_correction_repository.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// The "Rättelser från appen" section of the admin "Förslag" tab (BUT-2483).
///
/// Nothing is logged about a correction but its id: the name is free text.
class FoodCorrectionsViewModel extends BaseViewModel {
  FoodCorrectionsViewModel({
    FoodCorrectionRepository? repository,
    Future<String?> Function(int number)? foodName,
  }) : _repositoryOverride = repository,
       _foodName = foodName ?? _bundledFoodName;

  final FoodCorrectionRepository? _repositoryOverride;
  final Future<String?> Function(int number) _foodName;

  // Resolved on first use, so a failure to resolve is a load error here and
  // leaves the proposals above it alone.
  FoodCorrectionRepository get _repository =>
      _repositoryOverride ?? ServiceLocator.get<FoodCorrectionRepository>();

  List<FoodCorrection> _items = const [];
  final Map<String, String> _foodNames = {};
  final Set<String> _resolving = {};
  bool _loaded = false;

  List<FoodCorrection> get items => _items;

  /// False until the first read has answered or failed.
  bool get hasLoaded => _loaded;

  bool isResolving(String id) => _resolving.contains(id);

  /// The bundled food table's name for a food correction, when it has one.
  String? foodNameOf(FoodCorrection c) => _foodNames[c.target];

  static Future<String?> _bundledFoodName(int number) async {
    final table = await ServiceLocator.tryGet<NutritionService>()?.table();
    return table?.food(number)?.name;
  }

  Future<void> load() async {
    await executeAsyncVoid(() async {
      _items = await _repository.fetchQueue();
    }, errorPrefix: AppLocale.current.adminCorrectionsLoadFailed);
    if (isDisposed) return;
    _loaded = true;
    notifyListeners();
    await _loadFoodNames();
  }

  Future<void> _loadFoodNames() async {
    var found = false;
    for (final c in _items) {
      if (c.kind != FoodCorrectionKind.food) continue;
      final number = int.tryParse(c.target);
      if (number == null) continue;
      try {
        final name = await _foodName(number);
        if (name == null) continue;
        _foodNames[c.target] = name;
        found = true;
      } catch (e) {
        AppLogger.warning('Food name lookup failed: ${e.runtimeType}');
        break;
      }
    }
    if (found && !isDisposed) notifyListeners();
  }

  /// True when the server removed it; the row stays otherwise.
  Future<bool> resolve(String id) async {
    if (isDisposed || !_resolving.add(id)) return false;
    notifyListeners();
    try {
      await _repository.resolve(id);
      _items = [
        for (final c in _items)
          if (c.id != id) c,
      ];
      return true;
    } catch (e) {
      AppLogger.warning('Resolving correction $id failed: ${e.runtimeType}');
      return false;
    } finally {
      _resolving.remove(id);
      if (!isDisposed) notifyListeners();
    }
  }
}
