// lib/widgets/family/leave_household_row.dart

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/social_group_detail_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/social/groups/leave_group_flow.dart';

/// "Lämna hushållet", last in Mitt hushåll (H-66). A household is left by
/// leaving the group it belongs to; the group is read first when the row is
/// tapped, so the row itself costs no read.
class LeaveHouseholdRow extends StatefulWidget {
  const LeaveHouseholdRow({required this.groupId, super.key});

  final String groupId;

  @override
  State<LeaveHouseholdRow> createState() => _LeaveHouseholdRowState();
}

class _LeaveHouseholdRowState extends State<LeaveHouseholdRow> {
  bool _busy = false;

  Future<void> _leave() async {
    if (_busy) return;
    _busy = true;
    final viewModel = SocialGroupDetailViewModel.forGroup(widget.groupId);
    try {
      try {
        await viewModel.loadGroupData();
      } catch (_) {
        // The view model has logged it; a missing group is handled below.
      }
      if (!mounted) return;
      final group = viewModel.group;
      if (group == null) {
        _showFailure();
        return;
      }
      await LeaveGroupFlow.run(
        context,
        viewModel: viewModel,
        group: group,
        asHousehold: true,
        // The row shows only with someone else in the household; a group
        // without them is still being put in step by the server.
        onDeleteEmptyGroup: () async {
          if (mounted) _showFailure();
        },
        onLeft: (message) {
          SnackBarUtils.showSuccess(context, message);
          Navigator.of(context).maybePop();
        },
      );
    } finally {
      viewModel.dispose();
      _busy = false;
    }
  }

  void _showFailure() => SnackBarUtils.showFailure(
    context,
    what: context.l10n.householdLeaveFailed,
  );

  @override
  Widget build(BuildContext context) => ButleryListSection(
    rows: [
      ButleryListRow.danger(
        label: context.l10n.householdLeaveRow,
        identifier: 'household-leave',
        onTap: _leave,
      ),
    ],
  );
}
