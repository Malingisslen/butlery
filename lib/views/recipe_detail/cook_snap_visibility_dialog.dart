import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// BUT-1214: pre-upload dialog offering the per-snap visibility override —
/// "Samma som receptet" (default) or "Bara jag". [message] is the BUT-901
/// audience disclosure built by the caller (public wording or the resolved
/// shared-audience names). Returns the chosen visibility, null on cancel.
///
/// Square design-language restyle approved 2026-06-11 (in-review sign-off):
/// squared dialog on cream, lowercase title in the dialog title role, boxed
/// option tiles with check indicators instead of Material radios.
Future<CookSnapVisibility?> showCookSnapVisibilityDialog(
  BuildContext context, {
  required String message,
}) {
  var selected = CookSnapVisibility.sameAsRecipe;
  return showButleryDialog<CookSnapVisibility>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => ButleryDialog.confirm(
        title: ctx.l10n.cookSnapVisibilityTitle.toLowerCase(),
        primaryLabel: ctx.l10n.cookSnapVisibilityConfirm,
        onPrimary: () => Navigator.pop(ctx, selected),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: AppDimensions.space8),
            _VisibilityOptionTile(
              key: const ValueKey('cook-snap-visibility-same'),
              title: ctx.l10n.cookSnapVisibilityChoiceSame,
              selected: selected == CookSnapVisibility.sameAsRecipe,
              onTap: () => setDialogState(
                () => selected = CookSnapVisibility.sameAsRecipe,
              ),
            ),
            const SizedBox(height: AppDimensions.space4),
            _VisibilityOptionTile(
              key: const ValueKey('cook-snap-visibility-only-me'),
              title: ctx.l10n.cookSnapVisibilityChoiceOnlyMe,
              subtitle: ctx.l10n.cookSnapVisibilityChoiceOnlyMeHint,
              selected: selected == CookSnapVisibility.onlyMe,
              onTap: () =>
                  setDialogState(() => selected = CookSnapVisibility.onlyMe),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Radio-style picker tile: boxed row with a tick mark. Selection state is
/// exposed via `Semantics(selected:)` per the radio-picker a11y rule.
class _VisibilityOptionTile extends StatelessWidget {
  const _VisibilityOptionTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  /// Tile inner padding and indicator-to-text gap.
  static const double _gap = AppDimensions.space12;

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: subtitle == null ? title : '$title. $subtitle',
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: selected ? PressSurface.raised : PressSurface.base,
          child: InkWell(
            onTap: onTap,
            // Chosen is surface.selected with a real text.primary border;
            // the others stand on the base surface with border.subtle.
            child: Ink(
              width: double.infinity,
              decoration: BoxDecoration(
                color: selected ? cs.surfaceContainerHighest : cs.surface,
              ),
              child: Container(
                padding: const EdgeInsets.all(_gap),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: selected ? cs.onSurface : cs.outlineVariant,
                    width: selected
                        ? AppDimensions.borderWidthOutlinedEdge
                        : AppDimensions.borderWidthStandard,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ButleryCheckboxMark(checked: selected),
                    const SizedBox(width: _gap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppTextStyles.bodyMedium),
                          if (subtitle != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppDimensions.space4,
                              ),
                              child: Text(
                                subtitle!,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
