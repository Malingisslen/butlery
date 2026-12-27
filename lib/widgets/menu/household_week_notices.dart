import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/viewmodels/menu/week_conflict_types.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';

/// What another member's save, replacing the week on screen, says to me.
sealed class HouseholdChangeNotice {
  const HouseholdChangeNotice();
}

/// "{name} ändrade veckan nyss"; [name] is null when the save cannot be
/// pinned on a member: the stamp did not move (a server rewrite) or its
/// author is not on the roster.
class WeekChangedNotice extends HouseholdChangeNotice {
  const WeekChangedNotice(this.name);
  final String? name;
}

/// A dish I changed was changed again by [name] after me.
class SameDishLostNotice extends HouseholdChangeNotice {
  const SameDishLostNotice(this.name);
  final String? name;
}

/// Classifies [change] for the account [me]; null when it is not someone
/// else's change (my own merge, or nothing visible).
HouseholdChangeNotice? classifyHouseholdChange(
  HouseholdWeekChange change, {
  required String? me,
  required List<HouseholdRosterMember> roster,
}) {
  if (change.savedHere) return null;
  String? nameOf(String? uid) {
    for (final m in roster) {
      if (m.isUser && m.memberId == uid) {
        final n = m.displayName.trim();
        return n.isEmpty ? null : n;
      }
    }
    return null;
  }

  final stampMoved =
      change.after.lastChanged != null &&
      change.after.lastChanged != change.before.lastChanged;
  final author = stampMoved ? change.after.lastChanged!.by : null;
  if (author != null && author == me) return null;
  if (me != null) {
    for (final mine in change.before.entries) {
      if (mine.changed?.by != me) continue;
      final now = change.after.entriesAt(mine.day, mine.slot);
      final replaced =
          now.isNotEmpty &&
          now.every((e) => e.recipeId != mine.recipeId) &&
          now.any((e) => e.changed != null && e.changed!.by != me);
      if (replaced) {
        final by = now.firstWhere((e) => e.changed?.by != me).changed!.by;
        return SameDishLostNotice(nameOf(by));
      }
    }
  }
  return WeekChangedNotice(nameOf(author));
}

/// Shows what the week menu's household streams report: a quiet notice for a
/// merge that kept both changes or for someone else's save, and a dialog only
/// when my change did not come along.
class HouseholdWeekNotices extends StatefulWidget {
  const HouseholdWeekNotices({
    super.key,
    required this.child,
    required this.merges,
    required this.changes,
    required this.me,
    required this.roster,
  });

  final Widget child;
  final Stream<HouseholdMerge> merges;
  final Stream<HouseholdWeekChange> changes;
  final String? Function() me;
  final List<HouseholdRosterMember> Function() roster;

  @override
  State<HouseholdWeekNotices> createState() => _HouseholdWeekNoticesState();
}

class _HouseholdWeekNoticesState extends State<HouseholdWeekNotices> {
  StreamSubscription<HouseholdMerge>? _mergeSub;
  StreamSubscription<HouseholdWeekChange>? _changeSub;

  @override
  void initState() {
    super.initState();
    _mergeSub = widget.merges.listen(_onMerge);
    _changeSub = widget.changes.listen(_onChange);
  }

  @override
  void dispose() {
    unawaited(_mergeSub?.cancel());
    unawaited(_changeSub?.cancel());
    super.dispose();
  }

  void _onMerge(HouseholdMerge merge) {
    if (!mounted) return;
    final l10n = context.l10n;
    switch (merge.outcome) {
      case HouseholdMergeOutcome.merged:
        SnackBarUtils.showInfo(context, l10n.householdWeekMergedSnack);
      // The later save wins by Malin's decision; the winner needs no notice.
      case HouseholdMergeOutcome.sameDish:
        break;
      case HouseholdMergeOutcome.lost:
        final parties = [
          for (final day in DayOfWeek.values)
            if (merge.before.isPartyOn(day) && !merge.after.isPartyOn(day)) day,
        ];
        if (merge.lost.isNotEmpty || parties.isNotEmpty) {
          unawaited(_showLost(merge.lost, parties));
        }
    }
  }

  Future<void> _showLost(
    List<WeeklyMenuPlanEntry> lost,
    List<DayOfWeek> parties,
  ) {
    final l10n = context.l10n;
    final lines = [
      for (final day in parties) l10n.partyLostInMerge(day.displayLabel),
      for (final e in lost)
        l10n.householdWeekLostBody(
          e.day.displayLabel,
          mealName(context, e.slot),
          e.recipeTitle,
        ),
    ];
    // Nothing to choose: the change is already gone, so one button only.
    return showButleryDialog<void>(
      context: context,
      builder: (_) => ButleryDialog.notice(
        title: l10n.householdWeekLostTitle,
        message: lines.join('\n'),
        closeLabel: l10n.householdWeekChangedOk,
      ),
    );
  }

  void _onChange(HouseholdWeekChange change) {
    if (!mounted) return;
    final notice = classifyHouseholdChange(
      change,
      me: widget.me(),
      roster: widget.roster(),
    );
    final l10n = context.l10n;
    final text = switch (notice) {
      null => null,
      WeekChangedNotice(:final name) =>
        name == null
            ? l10n.householdWeekChangedTitleNoName
            : l10n.householdWeekChangedTitle(name),
      SameDishLostNotice(:final name) =>
        name == null
            ? l10n.householdWeekSameDishLostNoName
            : l10n.householdWeekSameDishLost(name),
    };
    if (text != null) SnackBarUtils.showInfo(context, text);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
