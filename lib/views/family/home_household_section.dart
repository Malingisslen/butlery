import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/home_household_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/titled_list_sheet.dart';

/// The "Mitt hem" section of Mitt hushåll. Draws nothing unless the person is
/// in two or more households.
class HomeHouseholdSection extends StatelessWidget {
  const HomeHouseholdSection({super.key});

  Future<void> _open(BuildContext context) async {
    final vm = context.read<HomeHouseholdViewModel>();
    vm.beginChoice();
    final done = await showButlerySheet<HomeChoiceDone>(
      context: context,
      builder: (_) => ChangeNotifierProvider<HomeHouseholdViewModel>.value(
        value: vm,
        child: const HomeHouseholdSheet(),
      ),
    );
    if (done == null || !context.mounted) return;
    final l10n = context.l10n;
    SnackBarUtils.showUndo(
      context,
      l10n.homeHouseholdChanged(done.name),
      onUndo: () async {
        final ok = await vm.undo(done.previousId);
        if (!ok && context.mounted) {
          SnackBarUtils.showFailure(
            context,
            what: l10n.homeHouseholdChangeFailed,
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HomeHouseholdViewModel>();
    if (!vm.isVisible) return const SizedBox.shrink();
    final l10n = context.l10n;
    return ButleryListSection(
      title: l10n.homeHouseholdSection,
      rows: [
        ButleryListRow(
          label: l10n.homeHouseholdSection,
          leading: ButleryIcons.house,
          value: vm.current?.name,
          onTap: () => _open(context),
        ),
      ],
    );
  }
}

/// Public so widget tests can pump it without a route.
class HomeHouseholdSheet extends StatelessWidget {
  const HomeHouseholdSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HomeHouseholdViewModel>();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final margin = AppDimensions.layoutMarginOf(context);
    final sidePadding = EdgeInsets.symmetric(horizontal: margin);
    final errorText = switch (vm.choiceError) {
      HomeChoiceError.failed => l10n.homeHouseholdChangeFailed,
      HomeChoiceError.gone => l10n.homeHouseholdGone,
      null => null,
    };

    return TitledListSheet(
      title: l10n.homeHouseholdSheetTitle,
      emptyText: '',
      rows: [
        Padding(
          padding: sidePadding.copyWith(bottom: AppDimensions.space8),
          child: Text(
            l10n.homeHouseholdSheetHint,
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        RadioGroup<String>(
          groupValue: vm.selectedId,
          onChanged: (id) {
            if (id != null) vm.select(id);
          },
          child: Column(
            children: [
              for (final h in vm.households)
                ButleryRadioRow<String>(
                  key: ValueKey('home-household-${h.id}'),
                  value: h.id,
                  title: h.name,
                  enabled: !vm.isSaving,
                  subtitle: vm.hasSharedWeek(h)
                      ? l10n.homeHouseholdSharedWeek
                      : l10n.homeHouseholdNoSharedWeek,
                ),
            ],
          ),
        ),
        if (vm.showCopyNote)
          Padding(
            padding: sidePadding.copyWith(top: AppDimensions.space8),
            child: Text(
              l10n.homeHouseholdCopyNote,
              key: const ValueKey('home-household-copy-note'),
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        if (errorText != null)
          Padding(
            padding: sidePadding.copyWith(top: AppDimensions.space8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                errorText,
                key: const ValueKey('home-household-error'),
                style: AppTextStyles.bodySmall.copyWith(color: cs.error),
              ),
            ),
          ),
        Padding(
          padding: sidePadding.copyWith(
            top: AppDimensions.space16,
            bottom: AppDimensions.space16,
          ),
          child: ActionButtons.primaryButton(
            context,
            key: const ValueKey('home-household-confirm'),
            label: l10n.homeHouseholdChoose,
            onPressed: vm.canChoose
                ? () async {
                    final done = await vm.confirm();
                    if (done != null && context.mounted) {
                      Navigator.of(context).pop(done);
                    }
                  }
                : null,
          ),
        ),
      ],
    );
  }
}
