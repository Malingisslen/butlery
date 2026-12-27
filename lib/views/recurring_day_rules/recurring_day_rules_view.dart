// BUT-2490: "Fasta dagar", the saved weekly rules of the week menu.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recurring_day_rules/fixed_day_apply.dart';
import 'package:butlery/viewmodels/recurring_day_rules/recurring_day_rule_store.dart';
import 'package:butlery/viewmodels/recurring_day_rules_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_cell_sheet.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_field.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_grid.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_weeks_section.dart';

class RecurringDayRulesView extends StatefulWidget {
  const RecurringDayRulesView({
    this.scope = const RecurringRuleScope.personal(),
    super.key,
  });

  /// Whose rules: the signed-in user's own, or a group's.
  final RecurringRuleScope scope;

  @override
  State<RecurringDayRulesView> createState() => _RecurringDayRulesViewState();
}

class _RecurringDayRulesViewState extends State<RecurringDayRulesView> {
  late final RecurringDayRulesViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = RecurringDayRulesViewModel(
      store: widget.scope.createStore(),
      group: widget.scope.isGroup,
    );
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<RecurringDayRulesViewModel>.value(
      value: _vm,
      child: _RecurringDayRulesContent(scope: widget.scope),
    );
  }
}

class _RecurringDayRulesContent extends StatelessWidget {
  const _RecurringDayRulesContent({required this.scope});

  final RecurringRuleScope scope;

  void _saved(
    BuildContext context,
    RecurringDayRulesViewModel vm,
    FixedDayApply r,
  ) {
    if (!context.mounted) return;
    SnackBarUtils.showUndo(
      context,
      context.l10n.fixedDaysApplied,
      onUndo: () => unawaited(_undo(context, vm, r)),
    );
  }

  Future<void> _undo(
    BuildContext context,
    RecurringDayRulesViewModel vm,
    FixedDayApply r,
  ) async {
    if (!await vm.restore(r.before) && context.mounted) {
      SnackBarUtils.showFailure(context, what: vm.error!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<RecurringDayRulesViewModel>();
    final l = context.l10n;
    final canEdit = vm.canEdit;
    final group = scope.isGroup;
    return ButleryPage.undersida(
      title: group
          ? l.recurringRulesGroupTitle(scope.groupName.orEmpty())
          : l.recurringRulesTitle,
      body: ListView(
        padding: ButleryPageBody.margin(
          context,
          bottom: AppDimensions.space24,
        ),
        children: [
          // The own "Fasta dagar" always shows the usual week first (meny-inkop
          // 3d); a group's has no suggestion to steer.
          if (!group) ...[
            const UsualWeeksSection(),
            const SizedBox(height: AppDimensions.space16),
          ],
          if (canEdit) ...[
            FixedDayField(
              group: group,
              onApply: vm.applyField,
              onSaved: (r) => _saved(context, vm, r),
            ),
            const SizedBox(height: AppDimensions.space16),
          ],
          if (group) SectionHeading(l.recurringRulesGroupSection),
          FixedDayGrid(
            rules: vm.rules,
            lexicon: vm.lexicon,
            onTapCell: canEdit
                ? (day, meal) => unawaited(
                    showFixedDayCellSheet(
                      context,
                      viewModel: vm,
                      day: day,
                      meal: meal,
                    ),
                  )
                : null,
          ),
          if (!canEdit) ...[
            const SizedBox(height: AppDimensions.space16),
            _MemberInfo(text: l.recurringRulesGroupMemberInfo),
          ],
        ],
      ),
    );
  }
}

class _MemberInfo extends StatelessWidget {
  const _MemberInfo({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppDimensions.space8,
      children: [
        ButleryIcon(
          ButleryIcons.info,
          size: AppDimensions.iconSizeM,
          color: cs.onSurfaceVariant,
        ),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }
}
