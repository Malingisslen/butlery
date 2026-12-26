import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/household_dish_wishes_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wish_row.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wish_sheet.dart';

/// "Önskat till nästa vecka": the household's dish wishes under ⋮ in the
/// household week. One read when it opens; a tap on a row puts the
/// signed-in person's heart on or off.
class HouseholdDishWishesPage extends StatefulWidget {
  const HouseholdDishWishesPage({
    required this.viewModel,
    required this.recipes,
    this.plannedIds = const {},
    super.key,
  });

  final HouseholdDishWishesViewModel viewModel;
  final DishWishRecipes recipes;

  /// The dishes already in the week, which the sheet does not offer.
  final Set<String> plannedIds;

  @override
  State<HouseholdDishWishesPage> createState() =>
      _HouseholdDishWishesPageState();
}

class _HouseholdDishWishesPageState extends State<HouseholdDishWishesPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.viewModel.load());
  }

  @override
  void dispose() {
    widget.viewModel.dispose();
    super.dispose();
  }

  Future<void> _toggle(
    HouseholdDishWishesViewModel vm,
    HouseholdDishWish wish,
  ) async {
    final result = await vm.toggleHeart(wish);
    if (!mounted || result == DishWishResult.done) return;
    final l10n = context.l10n;
    SnackBarUtils.showFailure(
      context,
      what: switch (result) {
        DishWishResult.offline => l10n.dishWishOffline,
        DishWishResult.full => l10n.dishWishFull(HouseholdDishWish.cap),
        _ => vm.actionError ?? l10n.dishWishesLoadFailed,
      },
    );
  }

  Future<void> _openSheet() async {
    final made = await showDishWishSheet(
      context,
      viewModel: widget.viewModel,
      recipes: widget.recipes,
      plannedIds: widget.plannedIds,
    );
    if (made == true && mounted) {
      SnackBarUtils.showSuccess(context, context.l10n.dishWishSaved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ChangeNotifierProvider<HouseholdDishWishesViewModel>.value(
      value: widget.viewModel,
      child: ButleryPage.undersida(
        title: l10n.dishWishesTitle,
        backTo: l10n.menuWeek,
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.space16),
            child: FormButton(
              key: const ValueKey('dish-wishes-wish-button'),
              label: l10n.dishWishesWishButton,
              icon: ButleryIcons.heart,
              expand: true,
              onPressed: () => unawaited(_openSheet()),
            ),
          ),
        ),
        body: Consumer<HouseholdDishWishesViewModel>(
          builder: (context, vm, _) => _Body(
            vm: vm,
            onToggle: (wish) => unawaited(_toggle(vm, wish)),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.vm, required this.onToggle});

  final HouseholdDishWishesViewModel vm;
  final void Function(HouseholdDishWish wish) onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (vm.hasError) {
      return StateWidget.error(
        message: vm.error!,
        actionLabel: l10n.dishWishesRetry,
        onAction: () => unawaited(vm.load()),
      );
    }
    if (!vm.loaded) {
      return StateWidget.loading(message: l10n.dishWishesLoading);
    }
    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.dishWishesExplanation,
            style: AppTextStyles.bodyMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
          Expanded(
            child: vm.wishes.isEmpty
                ? StateWidget.empty(
                    icon: ButleryIcons.heart,
                    title: l10n.dishWishesEmpty,
                  )
                : ListView(
                    children: [
                      ButleryListSection(
                        rows: [
                          for (final wish in vm.wishes)
                            DishWishRow(
                              key: ValueKey('dish-wish-${wish.id}'),
                              title: wish.recipeTitle,
                              wishedBy: vm.namesFor(
                                wish,
                                you: l10n.dishWishesYou,
                                and: l10n.partialOutcomeListAnd,
                              ),
                              hearts: wish.heartCount,
                              mine: vm.iHeart(wish),
                              onToggle: () => onToggle(wish),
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
