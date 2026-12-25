import 'package:clock/clock.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/trash_item.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/trash_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_link.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';

/// One trashed recipe as a list row: its picture, its title and the days it
/// has left, with a restore button at the end. The row's text already says
/// the days; the warning mark only adds urgency.
class TrashRow extends StatelessWidget with ButleryFullBleedRow {
  const TrashRow({
    required this.item,
    required this.onTap,
    required this.onRestore,
    super.key,
  });

  /// Under this many days left the row carries the warning mark.
  static const int warnBelowDays = 3;

  final TrashItem item;

  /// Opens the sheet that restores or deletes for good.
  final VoidCallback onTap;

  /// Null while another change to the trash is under way.
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final days = TrashViewModel.daysLeft(item, clock.now());
    final urgent = days < warnBelowDays;
    final l10n = context.l10n;
    final locale = l10n.localeName;
    final now = clock.now();
    final left = l10n.trashDaysLeft(days);
    final deleted = item.deletedAt.toLocal();
    final today =
        deleted.year == now.year &&
        deleted.month == now.month &&
        deleted.day == now.day;
    final subtitle = urgent
        ? days == 0
              ? l10n.trashUrgentToday(left)
              : l10n.trashUrgentLeft(
                  left,
                  DateFormat.EEEE(locale).format(item.expireAt.toLocal()),
                )
        : l10n.trashRowDeleted(
            today
                ? l10n.trashDeletedToday
                : ContextualTimeFormatter.shortDate(
                    deleted,
                    localeName: locale,
                  ),
            left,
          );
    final cs = Theme.of(context).colorScheme;
    final warning = AppModeColors.textWarning(cs.brightness);
    final thumbnail = item.thumbnailUrl;
    return ButleryItemRow(
      padded: false,
      leading: RecipeThumbnail(
        imageUrls: thumbnail == null ? const [] : [thumbnail],
        size: AppDimensions.minTouchTarget,
      ),
      title: item.title,
      subtitle: urgent ? null : subtitle,
      meta: urgent
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ButleryIcon(
                  ButleryIcons.clock,
                  key: const ValueKey('trashUrgentMark'),
                  size: AppDimensions.space16,
                  color: warning,
                ),
                const SizedBox(width: AppDimensions.space4),
                Expanded(child: Text(subtitle)),
              ],
            )
          : null,
      onTap: onTap,
      stackTrailingAtLargeText: true,
      trailing: ButleryLink(
        key: const ValueKey('trashRestoreButton'),
        semanticLabel: l10n.trashRestoreRowLabel(item.title),
        onTap: onRestore,
        child: Text(
          l10n.trashRestoreButton,
          style: AppTextStyles.bodyBold.copyWith(
            color: context.modeColors.textLink,
          ),
        ),
      ),
    );
  }
}
