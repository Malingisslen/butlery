import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_strip.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_image_states.dart';

/// The recipe detail's nutrition entry points: the optional strip and the
/// always-present "Näringsvärden" button. Follows the portion scaler through
/// [portions].
class RecipeNutritionSection extends StatefulWidget {
  const RecipeNutritionSection({
    super.key,
    required this.recipe,
    required this.portions,
    this.viewModel,
    this.onAddPhoto,
  });

  final Recipe recipe;
  final int portions;

  /// Injected by tests; the section owns and disposes its own otherwise.
  final NutritionViewModel? viewModel;

  /// Set only for a recipe without a photo that the viewer can edit; draws
  /// the photo button beside "Näringsvärden".
  final VoidCallback? onAddPhoto;

  @override
  State<RecipeNutritionSection> createState() => _RecipeNutritionSectionState();
}

class _RecipeNutritionSectionState extends State<RecipeNutritionSection> {
  late final NutritionViewModel _vm;
  late final OwnProfileReader _userService;
  late PortionSize _portionSize;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.get<OwnProfileReader>();
    _portionSize = _currentPortionSize;
    _userService.addListener(_onProfileChanged);
    _vm =
        widget.viewModel ??
        NutritionViewModel(
          recipe: widget.recipe,
          currentPortions: widget.portions,
        );
    _vm.load();
  }

  @override
  void didUpdateWidget(RecipeNutritionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _vm.updatePortions(widget.portions);
    final before = oldWidget.recipe;
    final after = widget.recipe;
    final changed =
        before.id != after.id ||
        before.portions != after.portions ||
        !listEquals(before.ingredients, after.ingredients);
    if (changed) _vm.updateRecipe(after);
  }

  PortionSize get _currentPortionSize =>
      _userService.currentUserProfile?.portionSize ?? PortionSize.normal;

  // The summary reads the portion size when it is computed, so a change made
  // in settings or in the open sheet recomputes it.
  void _onProfileChanged() {
    final now = _currentPortionSize;
    if (now == _portionSize) return;
    _portionSize = now;
    _vm.refresh();
  }

  @override
  void dispose() {
    _userService.removeListener(_onProfileChanged);
    if (widget.viewModel == null) _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_vm, _userService]),
      builder: (context, _) {
        final showStrip =
            _userService.currentUserProfile?.showNutritionStrip ?? false;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showStrip)
              NutritionStrip(
                viewModel: _vm,
                onTap: () => showNutritionSheet(context, viewModel: _vm),
              ),
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space8),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ButleryTextButton(
                        label: context.l10n.nutritionButton,
                        icon: ButleryIcons.chevronRight,
                        iconAtEnd: true,
                        tone: ButleryTextButtonTone.link,
                        onPressed: () =>
                            showNutritionSheet(context, viewModel: _vm),
                      ),
                    ),
                  ),
                  if (widget.onAddPhoto != null) ...[
                    const SizedBox(width: AppDimensions.space12),
                    RecipeAddPhotoIconButton(onPressed: widget.onAddPhoto!),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
