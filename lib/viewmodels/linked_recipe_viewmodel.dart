import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// Opens the recipe behind one open link (BUT-681).
class LinkedRecipeViewModel extends BaseViewModel {
  LinkedRecipeViewModel({required String code, LinkedRecipeService? service})
    : _code = code,
      _service = service ?? ServiceLocator.get<LinkedRecipeService>();

  final String _code;
  final LinkedRecipeService _service;

  /// Null while the link is being opened and when it could not be.
  LinkedRecipe? get linked => _linked;
  LinkedRecipe? _linked;

  LinkedRecipeFailure? get failure => _failure;
  LinkedRecipeFailure? _failure;

  Future<void> open() async {
    _linked = null;
    _failure = null;
    notifyListeners();
    try {
      _linked = await _service.open(_code);
    } on LinkedRecipeException catch (e) {
      _failure = e.failure;
    }
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!isDisposed) super.notifyListeners();
  }
}
