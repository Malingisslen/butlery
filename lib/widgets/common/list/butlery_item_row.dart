// lib/widgets/common/list/butlery_item_row.dart
//
// The row for a thing in a list: a person, a category, a choice in a sheet.
// ButleryListRow is the settings-style row (label, value, chevron);
// this one leads with a widget (an avatar, a swatch, a glyph) and ends with
// a widget (a button, a count). It replaces ListTile in views.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// The edge a row can carry.
enum ButleryItemRowEdge { none, selected, error }

class ButleryItemRow extends StatelessWidget with ButleryFullBleedRow {
  const ButleryItemRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.leadingIcon,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.subtitleWidget,
    this.edge = ButleryItemRowEdge.none,
    this.excludeTitleSemantics = false,
    this.danger = false,
    this.selected = false,
    this.emphasised = false,
    this.showChevron = false,
    this.showCheck = false,
    this.enabled = true,
    this.padded = true,
    this.titleMaxLines,
    this.titleSuffix,
    this.meta,
    this.extraLine,
    this.muted = false,
    this.hairline = false,
    this.semanticLabel,
    this.checked,
    this.expanded,
    this.stackTrailingAtLargeText = false,
    this.alignTop = false,
    this.overline,
    super.key,
  }) : assert(
         leading == null || leadingIcon == null,
         'Give a leading widget or a leading glyph, not both.',
       ),
       assert(
         subtitle == null || subtitleWidget == null,
         'Give a subtitle string or a subtitle widget, not both.',
       ),
       assert(
         meta == null || (subtitle == null && subtitleWidget == null),
         'A meta line replaces the subtitle.',
       );

  final String title;
  final String? subtitle;

  /// A small label over the title, such as which course a dish is.
  final String? overline;

  /// An avatar, a colour swatch or any widget at the start.
  final Widget? leading;

  /// A glyph at the start, in secondary ink.
  final IconData? leadingIcon;

  /// A button or a count at the end, before the chevron or the check.
  final Widget? trailing;

  /// Null makes the row read-only unless [onLongPress] is set.
  final VoidCallback? onTap;

  /// The shortcut into multi-select on a selectable list (BUT-948).
  final VoidCallback? onLongPress;

  /// A subtitle that is more than one string, such as a failure line in the
  /// error colour. Replaces [subtitle].
  final Widget? subtitleWidget;

  /// An edge around the row: the chosen row in a multi-select, or the
  /// row whose action failed. An error edge replaces the selected one.
  final ButleryItemRowEdge edge;

  /// Leaves the title out of the announcement when something else on the
  /// row already carries the name, so it is not read twice.
  final bool excludeTitleSemantics;

  /// The row removes something: its glyph and title are drawn in error.
  final bool danger;

  /// The row is the chosen one: surface.selected behind it, the title in bold
  /// ink, read out as selected.
  final bool selected;

  /// The title in bold without the row being the chosen one, such as an
  /// unread notification.
  final bool emphasised;

  /// A chevron: the row leads somewhere.
  final bool showChevron;

  /// A check at the end of the chosen row. Drawn only when [selected].
  final bool showCheck;

  final bool enabled;

  /// The row's own side margin. Off inside a container that already has one.
  final bool padded;

  final int? titleMaxLines;

  /// Quiet words after the name on the same line, such as "· du".
  final String? titleSuffix;

  /// A line of its own making where words are not enough, such as time and
  /// a star with the rating. Drawn in caption style in place of the subtitle.
  final Widget? meta;

  /// A third line in italics: what the sender wrote with a share.
  final String? extraLine;

  /// A row for something no longer there: the title in secondary ink.
  final bool muted;

  /// A hairline under the row, for rows in a plain list with no container.
  final bool hairline;

  /// What a screen reader says for the whole row when the title and the line
  /// under it do not say which row it is.
  final String? semanticLabel;

  /// Non-null for a row that is ticked or not, as in a list to choose from;
  /// a screen reader says the state with the name.
  final bool? checked;

  /// Non-null for a row that opens more under itself; a screen reader says
  /// whether it is open.
  final bool? expanded;

  /// Drops [trailing] to a line under the name at large text. For a control
  /// wide enough to leave the name a sliver; a stepper, drag handle or
  /// checkbox keeps its place at the end.
  final bool stackTrailingAtLargeText;

  /// Keeps the leading and trailing widgets level with the title on a row of
  /// several lines.
  final bool alignTop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final titleColour = !enabled
        ? AppModeColors.textDisabled(cs.brightness)
        : danger
        ? cs.error
        : muted
        ? cs.onSurfaceVariant
        : cs.onSurface;
    final titleStyle =
        (selected || emphasised
                ? AppTextStyles.bodyBold
                : AppTextStyles.bodyMedium)
            .copyWith(color: titleColour);
    final textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (overline != null)
          Text(
            overline!,
            style: AppTextStyles.labelSmallBold.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ExcludeSemantics(
          excluding: excludeTitleSemantics,
          child: titleSuffix == null
              ? Text(
                  title,
                  maxLines: titleMaxLines,
                  overflow: titleMaxLines == null
                      ? null
                      : TextOverflow.ellipsis,
                  style: titleStyle,
                )
              : Text.rich(
                  TextSpan(
                    text: title,
                    style: titleStyle,
                    children: [
                      TextSpan(
                        text: ' · $titleSuffix',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  maxLines: titleMaxLines,
                  overflow: titleMaxLines == null
                      ? null
                      : TextOverflow.ellipsis,
                ),
        ),
        if (meta != null)
          DefaultTextStyle(
            style: AppTextStyles.captionBase.copyWith(
              color: cs.onSurfaceVariant,
            ),
            child: meta!,
          )
        else if (subtitleWidget != null)
          subtitleWidget!
        else if (subtitle != null)
          Text(
            subtitle!,
            style: AppTextStyles.captionBase.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        if (extraLine != null)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space4),
            child: Text(
              extraLine!,
              style: AppTextStyles.captionBase.copyWith(
                color: cs.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
      ],
    );
    // At large text the end control would leave the name a sliver, so it
    // drops to a line of its own under the name.
    final end = trailing;
    final stackEnd =
        end != null && stackTrailingAtLargeText && isLargeText(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: padded
              ? AppDimensions.space16
              : ButleryRowInset.of(context),
          vertical: AppDimensions.space8,
        ),
        child: Row(
          crossAxisAlignment: stackEnd || alignTop
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            if (leading != null) ...[
              ExcludeSemantics(child: leading!),
              const SizedBox(width: AppDimensions.space12),
            ] else if (leadingIcon != null) ...[
              ExcludeSemantics(
                child: ButleryIcon(
                  leadingIcon!,
                  color: danger ? cs.error : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppDimensions.space12),
            ],
            Expanded(
              child: stackEnd
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        textColumn,
                        const SizedBox(height: AppDimensions.space8),
                        end,
                      ],
                    )
                  : textColumn,
            ),
            if (end != null && !stackEnd) ...[
              const SizedBox(width: AppDimensions.space8),
              end,
            ],
            if (selected && showCheck) ...[
              const SizedBox(width: AppDimensions.space8),
              ExcludeSemantics(
                child: ButleryIcon(ButleryIcons.check, color: cs.tertiary),
              ),
            ] else if (showChevron) ...[
              const SizedBox(width: AppDimensions.space8),
              const ButleryChevron(),
            ],
          ],
        ),
      ),
    );

    final edgeColour = switch (edge) {
      ButleryItemRowEdge.none => null,
      ButleryItemRowEdge.selected => cs.onSurface,
      ButleryItemRowEdge.error => cs.error,
    };
    final ruled = hairline
        ? DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            child: content,
          )
        : content;
    final body = edgeColour == null
        ? ruled
        : DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(
                color: edgeColour,
                width: AppDimensions.borderWidthOutlinedEdge,
              ),
            ),
            child: ruled,
          );

    if (onTap == null && onLongPress == null) {
      return Semantics(
        container: true,
        label: semanticLabel,
        checked: checked,
        selected: selected ? true : null,
        child: body,
      );
    }
    final effectiveOnTap = enabled ? onTap : null;
    final effectiveOnLongPress = enabled ? onLongPress : null;
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      checked: checked,
      expanded: expanded,
      selected: selected ? true : null,
      onLongPress: effectiveOnLongPress,
      enabled: enabled,
      child: AnimatedPressable(
        enableHapticFeedback: false,
        enabled: effectiveOnTap != null || effectiveOnLongPress != null,
        child: Material(
          color: selected ? cs.surfaceContainerHighest : Colors.transparent,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: effectiveOnTap,
              onLongPress: effectiveOnLongPress,
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}
