/// "Vem lagar på {dag}?": the household's people for one dish, the
/// signed-in adult first, and "Ingen än" to take the cook off again.
library;

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';

/// What the sheet closes with. A dismissed sheet closes with null instead, so
/// "Ingen än" ([cookId] null) is told apart from leaving things as they are.
class CookPick {
  const CookPick(this.cookId);

  final String? cookId;
}

class CookPickerSheet extends StatelessWidget {
  const CookPickerSheet({
    super.key,
    required this.dayName,
    required this.roster,
    required this.currentUserId,
    required this.currentCookId,
  });

  /// The weekday as it reads in a sentence, lower case.
  final String dayName;

  /// The household as the week already loaded it: accounts and children.
  final List<HouseholdRosterMember> roster;
  final String? currentUserId;
  final String? currentCookId;

  static const Key nobodyKey = ValueKey('cook-picker-nobody');
  static Key rowKey(String id) => ValueKey('cook-picker-$id');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final me = currentUserId;
    final others = [
      for (final m in roster)
        if (m.memberId != me && m.displayName.trim().isNotEmpty) m,
    ];
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(
                l10n.weeklyMealCookTitle(dayName),
                style: AppTextStyles.titleSmall.copyWith(color: cs.onSurface),
              ),
            ),
            ButlerySheetCard(
              rows: [
                if (me != null)
                  _row(
                    context,
                    id: me,
                    title: l10n.weeklyMealCookYou,
                    avatarName: _nameOf(me) ?? l10n.weeklyMealCookYou,
                  ),
                for (final m in others)
                  _row(
                    context,
                    id: m.memberId,
                    title: m.displayName.trim(),
                    avatarName: m.displayName.trim(),
                  ),
                ButleryItemRow(
                  key: nobodyKey,
                  leading: ButleryIcon(ButleryIcons.user, color: cs.secondary),
                  title: l10n.weeklyMealCookNobody,
                  selected: currentCookId == null,
                  showCheck: true,
                  onTap: () => Navigator.of(context).pop(const CookPick(null)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String? _nameOf(String id) {
    for (final m in roster) {
      if (m.memberId == id && m.displayName.trim().isNotEmpty) {
        return m.displayName.trim();
      }
    }
    return null;
  }

  Widget _row(
    BuildContext context, {
    required String id,
    required String title,
    required String avatarName,
  }) {
    return ButleryItemRow(
      key: rowKey(id),
      leading: AvatarCircle(displayName: avatarName),
      title: title,
      selected: currentCookId == id,
      showCheck: true,
      onTap: () => Navigator.of(context).pop(CookPick(id)),
    );
  }
}
