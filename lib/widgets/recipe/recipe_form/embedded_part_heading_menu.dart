import 'package:flutter/material.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';

/// The menu on a baked-in part's heading in the editor.
class EmbeddedPartHeadingMenu extends StatefulWidget {
  const EmbeddedPartHeadingMenu({
    required this.headingId,
    required this.viewModel,
    super.key,
  });

  final String headingId;
  final RecipeFormViewModel viewModel;

  @override
  State<EmbeddedPartHeadingMenu> createState() =>
      _EmbeddedPartHeadingMenuState();
}

enum _PartAction { changeAmount, update, remove, makePlain }

class _EmbeddedPartHeadingMenuState extends State<EmbeddedPartHeadingMenu> {
  late final UnifiedRecipeService _recipes;

  @override
  void initState() {
    super.initState();
    _recipes = ServiceLocator.get<UnifiedRecipeService>();
  }

  Recipe? get _original {
    final id = widget.viewModel.parts.partAt(widget.headingId)?.sourceRecipeId;
    return id == null ? null : _recipes.getRecipeById(id);
  }

  @override
  Widget build(BuildContext context) {
    return ButleryMenu<_PartAction>(
      semanticLabel: context.l10n.a11yPartMenu,
      onSelected: (action) => _run(context, action),
      choices: [
        ButleryMenuChoice(
          value: _PartAction.changeAmount,
          label: context.l10n.recipePartChangeAmount,
        ),
        ButleryMenuChoice(
          value: _PartAction.update,
          label: context.l10n.recipePartUpdate,
          // The original is only looked up in the recipes already loaded.
          enabled: _original != null,
        ),
        ButleryMenuChoice(
          value: _PartAction.makePlain,
          label: context.l10n.recipePartMakePlain,
        ),
        ButleryMenuChoice(
          value: _PartAction.remove,
          label: context.l10n.recipePartRemove,
          icon: ButleryIcons.trash2,
          danger: true,
          dividerBefore: true,
        ),
      ],
    );
  }

  Future<void> _run(BuildContext context, _PartAction action) async {
    final vm = widget.viewModel;
    final id = widget.headingId;
    final part = vm.parts.partAt(id);
    if (part == null) return;
    switch (action) {
      case _PartAction.changeAmount:
        final scale = await showButlerySheet<double>(
          context: context,
          builder: (_) => _ScaleSheet(current: part.scale),
        );
        if (scale == null || scale == part.scale) return;
        vm.editParts((p) => p.changeScale(id, scale));
      case _PartAction.update:
        final original = _original;
        if (original == null) return;
        if (vm.parts.isUpToDate(id, original)) {
          SnackBarUtils.showInfo(context, context.l10n.recipePartUpToDate);
          return;
        }
        final heading = part.heading;
        final failure = vm.editParts(
          (p) => p.updateFromOriginal(
            id,
            original,
            dishHeading: EmbeddedPartFlow.dishHeading(context, vm),
          ),
        );
        if (failure == null) {
          SnackBarUtils.showInfo(
            context,
            context.l10n.recipePartUpdated(heading),
          );
        } else {
          EmbeddedPartFlow.report(context, failure);
        }
      case _PartAction.remove:
        final confirmed = await DestructiveConfirmationDialog.show(
          context,
          title: context.l10n.recipePartRemoveTitle(part.heading),
          message: context.l10n.recipePartRemoveMessage,
          primaryActionText: context.l10n.recipePartRemove,
        );
        if (confirmed != true) return;
        vm.editParts((p) {
          p.removePart(id);
          return null;
        });
      case _PartAction.makePlain:
        vm.editParts((p) {
          p.makePlain(id);
          return null;
        });
    }
  }
}

class _ScaleSheet extends StatelessWidget {
  const _ScaleSheet({required this.current});

  final double current;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        0,
        AppDimensions.space16,
        AppDimensions.space24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.recipePartChangeAmount,
            style: AppTextStyles.sectionHeader.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
          Wrap(
            spacing: AppDimensions.space8,
            runSpacing: AppDimensions.space8,
            children: [
              for (final s in EmbeddedPartBaker.scales)
                ButleryChoiceChip(
                  label: partScaleLabel(context, s),
                  selected: s == current,
                  onSelected: (_) => Navigator.pop(context, s),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
