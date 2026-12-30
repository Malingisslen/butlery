// lib/widgets/common/menus/butlery_menu.dart
//
// The ⋯ menu on a card or a header, as a sheet, and the dropdown in a form
// (butlery_dropdown.dart). A view hands
// over the choices; the glyph, the touch target, the focus ring, the arrow
// colours and the row layout are drawn here.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/components/input_themes.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/labeled_field.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

part 'butlery_menu_featured.dart';
part 'butlery_menu_sheet.dart';
part 'butlery_dropdown.dart';

/// One choice in a [ButleryMenu].
class ButleryMenuChoice<T> {
  const ButleryMenuChoice({
    required this.value,
    required this.label,
    this.icon,
    this.danger = false,
    this.enabled = true,
    this.dividerBefore = false,
    this.tabularFigures = false,
    this.itemKey,
    this.selected = false,
    this.trailingIcon,
    this.iconColor,
    this.subtitle,
    this.featured = false,
    this.featuredLabel,
  });

  final T value;
  final String label;
  final IconData? icon;

  /// Drawn as a large button in the row on top of the menu, with the icon over
  /// the label, instead of as a list row. A menu keeps these to a few.
  final bool featured;

  /// The short words under the icon of a [featured] button; [label] stays
  /// the name a screen reader gives.
  final String? featuredLabel;

  /// Drawn in text.danger: the choice removes something.
  final bool danger;
  final bool enabled;

  /// A hairline above the choice, to set a destructive one apart.
  final bool dividerBefore;

  /// The label in tabular figures, for a choice that carries a count such as
  /// "Markera alla 24".
  final bool tabularFigures;

  /// Lets a test find the row.
  final Key? itemKey;

  /// The choice now in force: its glyph is drawn in the text colour.
  final bool selected;

  /// A glyph after the label, as the arrow that gives a sort direction.
  final IconData? trailingIcon;

  /// The glyph in this colour, when only it should stand out, as the flag of
  /// a report choice; [danger] colours the words too.
  final Color? iconColor;

  /// A second line under the label.
  final String? subtitle;
}

/// Opens [choices] in a bottom sheet (U-14) and returns the value picked, or
/// null when the sheet is closed without one. The rows sit in white cards,
/// split where a choice asks for a divider. [semanticLabel] names the sheet
/// for a screen reader; no title is drawn.
Future<T?> showButleryMenuSheet<T>(
  BuildContext context, {
  required List<ButleryMenuChoice<T>> choices,
  required String semanticLabel,
  Stream<List<ButleryMenuChoice<T>>>? updates,
}) {
  Widget content(List<ButleryMenuChoice<T>> rows) =>
      _MenuSheet<T>(choices: rows, semanticLabel: semanticLabel);
  return showButlerySheet<T>(
    context: context,
    builder: (_) => updates == null
        ? content(choices)
        : StreamBuilder<List<ButleryMenuChoice<T>>>(
            stream: updates,
            initialData: choices,
            builder: (_, state) => content(state.data ?? choices),
          ),
  );
}

/// A button that opens a sheet of [choices] and reports the one picked.
class ButleryMenu<T> extends StatelessWidget {
  const ButleryMenu({
    required this.choices,
    required this.onSelected,
    required this.semanticLabel,
    this.watchChoices,
    this.icon = ButleryIcons.moreVertical,
    this.iconColor,
    this.child,
    this.iconWidget,
    this.padding,
    this.style,
    super.key,
  });

  final List<ButleryMenuChoice<T>> choices;
  final Stream<List<ButleryMenuChoice<T>>> Function(
    List<ButleryMenuChoice<T>> choices,
  )?
  watchChoices;
  final ValueChanged<T> onSelected;

  /// What the button opens, from l10n: "Fler val för receptet".
  final String semanticLabel;

  final IconData icon;
  final Color? iconColor;

  /// Draws the button as this widget instead of the ⋯ glyph, such as a
  /// "Sortera" pill, or the paper ring on a photo. The menu rows are the same.
  final Widget? child;

  /// Draws the button as this widget in the icon slot, which keeps the icon
  /// button's name and tap target, as the ring on a photo does.
  final Widget? iconWidget;
  final EdgeInsetsGeometry? padding;
  final ButtonStyle? style;

  Future<void> _open(BuildContext context) async {
    if (choices.isEmpty) return;
    final picked = await showButleryMenuSheet<T>(
      context,
      choices: choices,
      semanticLabel: semanticLabel,
      updates: watchChoices?.call(choices),
    );
    if (picked != null && context.mounted) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    assert(
      choices
          .where((c) => c.featured)
          .every(
            (c) =>
                c.enabled &&
                !c.danger &&
                !c.dividerBefore &&
                c.subtitle == null,
          ),
      'a featured choice is a plain enabled button',
    );
    final child = this.child;
    if (child != null) {
      return Tooltip(
        message: semanticLabel,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(onTap: () => _open(context), child: child),
        ),
      );
    }
    return PressFill(
      surface: PressSurface.base,
      child: IconButton(
        tooltip: semanticLabel,
        padding: padding ?? const EdgeInsets.all(AppDimensions.space8),
        style: style,
        icon: iconWidget ?? ButleryIcon(icon, color: iconColor),
        onPressed: () => _open(context),
      ),
    );
  }
}

/// One option in a [ButleryDropdown].
class ButleryDropdownOption<T> {
  const ButleryDropdownOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.header = false,
    this.error = false,
    this.indented = false,
    this.subtitleSuffix,
    this.subtitleSuffixColor,
  });

  final T value;
  final String label;

  /// A heading over the options below it: drawn bold and not pickable.
  final bool header;

  /// The label in the error colour, for a stored value that no longer exists.
  final bool error;

  /// Set in under a [header].
  final bool indented;

  /// A second line under the label, as the item count under a list's name.
  final String? subtitle;

  /// Words after the second line, in their own colour, as the permission
  /// after a list's item count.
  final String? subtitleSuffix;
  final Color? subtitleSuffixColor;

  /// A glyph before the label, as the eye, pencil or crown of a permission.
  final IconData? icon;
  final Color? iconColor;
}

class _OptionRow<T> extends StatelessWidget {
  const _OptionRow({required this.option, this.compact = false});

  final ButleryDropdownOption<T> option;

  /// Label and glyph only: the closed field is one line high.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final second = compact ? null : option.subtitle;
    // Cut to one line at the normal text size; the name wraps when the user
    // has asked for larger text.
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1;
    if (option.icon == null && second == null) {
      final text = Text(
        option.label,
        overflow: TextOverflow.ellipsis,
        style: option.header
            ? AppTextStyles.labelMediumBold
            : option.error
            ? AppTextStyles.formOption.copyWith(color: cs.error)
            : null,
      );
      return option.indented
          ? Padding(padding: AppDimensions.paddingOnlyStart8, child: text)
          : text;
    }
    return Row(
      children: [
        if (option.icon != null) ...[
          ButleryIcon(option.icon!, color: option.iconColor),
          const SizedBox(width: AppDimensions.space8),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                option.label,
                maxLines: largeText ? null : 1,
                overflow: largeText ? null : TextOverflow.ellipsis,
              ),
              if (second != null)
                Text.rich(
                  TextSpan(
                    text: second,
                    children: [
                      if (option.subtitleSuffix != null)
                        TextSpan(
                          text: ' · ${option.subtitleSuffix}',
                          style: TextStyle(
                            color:
                                option.subtitleSuffixColor ??
                                cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  style: AppTextStyles.captionBase.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
