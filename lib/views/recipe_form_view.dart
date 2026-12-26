// lib/views/recipe_form_view.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/views/recipe_form/recipe_form_page.dart';

/// The one recipe form. Providers differ per entry: only an edit registers the
/// auth and collaborative-status providers.
class RecipeFormView extends StatefulWidget {
  const RecipeFormView({
    super.key,
    required this.entry,
    this.recipe,
    this.importedWithoutIngredients = false,
    this.relatedRecipeNames = const [],
    this.navigateToDetailOnSave = true,
    this.adjustSteps = false,
    this.stepSwaps = const [],
  }) : assert(
         entry != RecipeFormEntry.edit || recipe != null,
         'An edit needs the recipe it edits',
       );

  final RecipeFormEntry entry;
  final Recipe? recipe;
  final bool importedWithoutIngredients;
  final List<String> relatedRecipeNames;
  final bool navigateToDetailOnSave;
  final bool adjustSteps;
  final List<ShownSwap> stepSwaps;

  @override
  State<RecipeFormView> createState() => _RecipeFormViewState();
}

class _RecipeFormViewState extends State<RecipeFormView> {
  CollaborativeStatusViewModel? _collaborativeStatusViewModel;

  @override
  void initState() {
    super.initState();
    if (widget.entry.isEdit) {
      _collaborativeStatusViewModel =
          ServiceLocator.get<CollaborativeStatusViewModel>();
    }
  }

  @override
  void dispose() {
    _collaborativeStatusViewModel?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = RecipeFormPage(
      entry: widget.entry,
      recipe: widget.recipe,
      importedWithoutIngredients: widget.importedWithoutIngredients,
      navigateToDetailOnSave: widget.navigateToDetailOnSave,
      adjustSteps: widget.adjustSteps,
      stepSwaps: widget.stepSwaps,
    );
    if (widget.entry.isEdit) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(
            value: ServiceLocator.get<AuthService>(),
          ),
          ChangeNotifierProvider<RecipeFormViewModel>(
            create: (_) => RecipeFormViewModel(
              recipeService: ServiceLocator.get(),
              initialRecipe: widget.recipe,
            ),
          ),
          ChangeNotifierProvider<CollaborativeStatusViewModel>.value(
            value: _collaborativeStatusViewModel!,
          ),
        ],
        child: page,
      );
    }
    return ChangeNotifierProvider(
      create: (_) => RecipeFormViewModel(
        recipeService: ServiceLocator.get(),
        initialRecipe: widget.recipe,
        isTemplate: widget.entry.isTemplate,
        relatedNames: widget.relatedRecipeNames,
      ),
      child: page,
    );
  }
}
