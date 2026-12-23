import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/household_dish_wishes_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/choice_option.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/search_filter_widget.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// The recipes a wish can be made for: read from memory when the sheet opens.
/// The shared ones are the household pool's, which a suggestion reads too.
class DishWishRecipes {
  const DishWishRecipes({required this.own, required this.shared});

  final List<Recipe> Function() own;
  final Future<List<Recipe>> Function() shared;

  factory DishWishRecipes.fromLocator(String userId) => DishWishRecipes(
    own: () => ServiceLocator.get<UnifiedRecipeService>().personalRecipes,
    shared: () async =>
        await ServiceLocator.tryGet<HouseholdRecipePoolService>()
            ?.sharedRecipesFor(userId) ??
        const [],
  );
}

/// Opens "Önska en rätt". Pops true once a wish was made.
Future<bool?> showDishWishSheet(
  BuildContext context, {
  required HouseholdDishWishesViewModel viewModel,
  required DishWishRecipes recipes,
  Set<String> plannedIds = const {},
}) => showButlerySheet<bool>(
  context: context,
  maxHeightFraction: 0.9,
  builder: (_) => DishWishSheet(
    viewModel: viewModel,
    recipes: recipes,
    plannedIds: plannedIds,
  ),
);

class DishWishSheet extends StatefulWidget {
  const DishWishSheet({
    required this.viewModel,
    required this.recipes,
    this.plannedIds = const {},
    super.key,
  });

  final HouseholdDishWishesViewModel viewModel;
  final DishWishRecipes recipes;
  final Set<String> plannedIds;

  @override
  State<DishWishSheet> createState() => _DishWishSheetState();
}

class _DishWishSheetState extends State<DishWishSheet> {
  String _query = '';
  List<Recipe> _shared = const [];
  // Null is the signed-in adult; otherwise a child's profile id.
  String? _forProfileId;
  String? _message;
  bool _busy = false;

  HouseholdDishWishesViewModel get _vm => widget.viewModel;

  @override
  void initState() {
    super.initState();
    if (_vm.isAdult) unawaited(_loadShared());
  }

  Future<void> _loadShared() async {
    try {
      final shared = await widget.recipes.shared();
      if (mounted) setState(() => _shared = shared);
    } catch (_) {
      // Own recipes still offer; the shared ones are an extra.
    }
  }

  Future<void> _wish(DishWishCandidate candidate) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = await _vm.wish(
      candidate.wish,
      forProfileId: _forProfileId,
    );
    if (!mounted) return;
    final l10n = context.l10n;
    if (result == DishWishResult.done) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _message = switch (result) {
        DishWishResult.offline => l10n.dishWishOffline,
        DishWishResult.full => l10n.dishWishFull(HouseholdDishWish.cap),
        _ => _vm.actionError ?? l10n.dishWishesLoadFailed,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final children = _vm.isAdult ? _vm.children : const [];
    final offered = _vm.candidates(
      own: widget.recipes.own(),
      shared: _shared,
      planned: widget.plannedIds,
      query: _query,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: AppDimensions.responsiveContentPadding(context),
            child: Text(
              l10n.dishWishesWishButton,
              style: AppTextStyles.titleLarge,
            ),
          ),
          if (children.isNotEmpty) ...[
            Padding(
              padding: AppDimensions.responsiveContentPadding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppDimensions.space8,
                children: [
                  const SizedBox(height: AppDimensions.space8),
                  Text(
                    l10n.dishWishSheetWhoWishes,
                    style: AppTextStyles.bodyBold,
                  ),
                  ChoiceOptionWrap<String?>(
                    values: [null, for (final c in children) c.memberId],
                    labelOf: (id) => id == null
                        ? l10n.dishWishSheetMe
                        : children
                              .firstWhere((c) => c.memberId == id)
                              .displayName,
                    selected: _forProfileId,
                    onChanged: (id) => setState(() => _forProfileId = id),
                  ),
                ],
              ),
            ),
          ],
          SearchFilterWidget.searchOnly(
            searchQuery: _query,
            onSearchChanged: (q) => setState(() => _query = q),
            searchHint: l10n.dishWishSheetSearchHint,
            padding: AppDimensions.responsiveContentPadding(context),
          ),
          if (_message != null)
            Padding(
              padding: AppDimensions.responsiveContentPadding(context),
              child: FieldErrorLine(_message!),
            ),
          SearchNoteRow(_query),
          Flexible(
            child: offered.isEmpty
                ? Padding(
                    padding: AppDimensions.responsiveContentPadding(context),
                    child: Text(
                      searchUnclearText(context, _query) ??
                          l10n.dishWishSheetNoRecipes,
                      style: AppTextStyles.bodyMedium,
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    padding: AppDimensions.responsiveContentPadding(context),
                    children: [
                      ButlerySheetCard(
                        margin: false,
                        rows: [
                          for (final c in offered)
                            ButleryListRow(
                              key: ValueKey(
                                'dish-wish-candidate-${c.wish.ownerId}_${c.recipe.id}',
                              ),
                              label: c.recipe.title,
                              onTap: () => unawaited(_wish(c)),
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
