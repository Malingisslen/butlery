import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:flutter/material.dart';

/// "Läste snabt som snabbt", under the shut wish field (Malin 2026-12-24,
/// variant A). What was typed stays in the field; "Ändra" opens it with the
/// first of the words marked.
class WishReadAsRow extends StatelessWidget {
  const WishReadAsRow({required this.slips, required this.onEdit, super.key});

  final List<WishSlip> slips;
  final ValueChanged<WishSlip> onEdit;

  /// Around what was read, so the sentence can be translated whole and still
  /// be drawn with those words bold.
  static const _mark = '\u0001';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final style = AppTextStyles.bodyMedium.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final said = l.menuReadAs(
      _joined(l.commonListAnd, [
        for (final slip in slips)
          l.menuReadAsWord(slip.typed, '$_mark${slip.read}$_mark'),
      ]),
    );
    final margin = ButleryTopBar.sideMargin(context);
    return Padding(
      key: const ValueKey('wish-read-as'),
      // The dense button insets its words 12 (8 and the label's 4), so they
      // end on the page margin.
      padding: EdgeInsetsDirectional.fromSTEB(
        margin,
        0,
        margin - AppDimensions.space12,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text.rich(
                TextSpan(
                  style: style,
                  children: [
                    for (final (i, part) in said.split(_mark).indexed)
                      TextSpan(
                        text: part,
                        style: i.isOdd
                            ? AppTextStyles.bodyBold.copyWith(
                                color: theme.colorScheme.onSurface,
                              )
                            : null,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          ButleryTextButton(
            dense: true,
            label: l.menuReadAsEdit,
            semanticLabel: l.menuReadAsEditLabel(slips.first.typed),
            onPressed: () => onEdit(slips.first),
          ),
        ],
      ),
    );
  }

  static String _joined(String and, List<String> parts) => parts.length < 2
      ? parts.join()
      : '${parts.sublist(0, parts.length - 1).join(', ')} $and ${parts.last}';
}
