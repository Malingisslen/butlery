import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/admin/nutrition_review_viewmodel.dart';
import 'package:butlery/viewmodels/admin/pending_proposals_viewmodel.dart';
import 'package:butlery/views/admin/nutrition_review_dialogs.dart';
import 'package:butlery/views/admin/nutrition_row_card.dart';
import 'package:butlery/views/admin/widgets/admin_stat_card.dart';
import 'package:butlery/views/admin/widgets/admin_tab_header.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// Admin-only "Näring" tab: the nutrition list with flags, weight
/// comparisons and the Stämmer / Fel / Ändra actions that queue proposals
/// for the next pull request.
class NutritionReviewView extends StatefulWidget {
  const NutritionReviewView({super.key, this.viewModel, this.pendingViewModel});

  /// Injected by tests; the tab builds its own otherwise.
  final NutritionReviewViewModel? viewModel;
  final PendingProposalsViewModel? pendingViewModel;

  @override
  State<NutritionReviewView> createState() => _NutritionReviewViewState();
}

class _NutritionReviewViewState extends State<NutritionReviewView> {
  late final NutritionReviewViewModel _vm;
  late final PendingProposalsViewModel _pending;

  @override
  void initState() {
    super.initState();
    _vm = widget.viewModel ?? NutritionReviewViewModel();
    _pending = widget.pendingViewModel ?? PendingProposalsViewModel();
    _pending.addListener(_syncQueued);
    _vm.load();
    _pending.start();
  }

  void _syncQueued() => _vm.syncQueued(_pending.pendingNutritionKeys);

  @override
  void dispose() {
    _pending.removeListener(_syncQueued);
    _vm.dispose();
    _pending.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<NutritionReviewViewModel>.value(value: _vm),
        ChangeNotifierProvider<PendingProposalsViewModel>.value(
          value: _pending,
        ),
      ],
      child: const _Content(),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<NutritionReviewViewModel>();
    final l10n = context.l10n;
    return AdminTabPage(
      title: l10n.adminNutritionTitle,
      actions: [
        AppIconButton(
          icon: ButleryIcons.refreshCw,
          semanticLabel: l10n.adminRefresh,
          onPressed: vm.isLoading ? null : vm.load,
        ),
      ],
      body: _body(context, vm),
    );
  }

  Widget _body(BuildContext context, NutritionReviewViewModel vm) {
    final l10n = context.l10n;
    if (vm.isLoading && vm.totalCount == 0) {
      return StateWidget.loading(message: l10n.adminNutritionLoading);
    }
    if (vm.error != null || vm.totalCount == 0) {
      return StateWidget.error(
        message: vm.error ?? l10n.adminNutritionLoadFailed,
        actionLabel: l10n.adminRefresh,
        onAction: vm.load,
      );
    }
    final rows = vm.visible;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppDimensions.space8,
                runSpacing: AppDimensions.space8,
                children: [
                  AdminStatCard(
                    label: l10n.adminNutritionStatRows,
                    value: '${vm.totalCount}',
                  ),
                  AdminStatCard(
                    label: l10n.adminNutritionStatFlagged,
                    value: '${vm.flaggedCount}',
                  ),
                  AdminStatCard(
                    label: l10n.adminNutritionStatMissing,
                    value: '${vm.missingCount}',
                  ),
                ],
              ),
              const SizedBox(height: AppDimensions.space16),
              _Filters(vm: vm),
              if (vm.lvFailed)
                Padding(
                  padding: const EdgeInsets.only(top: AppDimensions.space8),
                  child: Text(
                    l10n.adminNutritionLvFailed,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: AppDimensions.space8),
              Text(l10n.adminNutritionShownOf(rows.length, vm.matchCount)),
            ],
          ),
        ),
        if (rows.isEmpty)
          StateWidget.empty(title: l10n.adminNutritionNoMatches)
        else
          for (final r in rows)
            NutritionRowCard(
              key: ValueKey(r.id),
              row: r,
              lv: vm.lvFor(r),
              queued: vm.queuedKeys.contains(r.id),
              onApprove: () => _approve(context, vm, r),
              onWrong: () =>
                  showNutritionWrongDialog(context, viewModel: vm, row: r),
              onEdit: () =>
                  showNutritionEditDialog(context, viewModel: vm, row: r),
            ),
        if (vm.hasMore)
          Padding(
            padding: const EdgeInsets.all(AppDimensions.space16),
            child: ButleryTextButton(
              key: const ValueKey('nutrition-show-more'),
              label: l10n.adminNutritionShowMore,
              onPressed: vm.showMore,
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: Text(
            l10n.adminNutritionSources,
            style: AppTextStyles.bodySmall,
          ),
        ),
      ],
    );
  }

  Future<void> _approve(
    BuildContext context,
    NutritionReviewViewModel vm,
    NutritionReviewRow row,
  ) async {
    final l10n = context.l10n;
    final snackBars = CapturedSnackBars.capture(context);
    if (await vm.approve(row)) {
      snackBars.showConfirmation(l10n.adminNutritionApproveQueued);
    }
  }
}

class _Filters extends StatefulWidget {
  const _Filters({required this.vm});

  final NutritionReviewViewModel vm;

  @override
  State<_Filters> createState() => _FiltersState();
}

class _FiltersState extends State<_Filters> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final vm = widget.vm;
    final labels = {
      NutritionListFilter.queue: l10n.adminNutritionFilterQueue,
      NutritionListFilter.flagged: l10n.adminNutritionFilterFlagged,
      NutritionListFilter.sourcesDisagree: l10n.adminNutritionFilterDisagree,
      NutritionListFilter.all: l10n.adminNutritionFilterAll,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StyledInput.text(
          controller: _search,
          hint: l10n.adminNutritionSearchHint,
          semanticLabel: l10n.adminNutritionSearchHint,
          onChanged: vm.setQuery,
        ),
        const SizedBox(height: AppDimensions.space8),
        Wrap(
          spacing: AppDimensions.space8,
          runSpacing: AppDimensions.space8,
          children: [
            for (final e in labels.entries)
              ButleryChoiceChip(
                key: ValueKey('nutrition-filter-${e.key.name}'),
                label: e.value,
                selected: vm.filter == e.key,
                onSelected: (_) => vm.setFilter(e.key),
              ),
          ],
        ),
      ],
    );
  }
}
