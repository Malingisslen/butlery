/// "Går ut snart" in [PantryView]: one box with the heading, the expiring
/// rows and "Visa recept" (V-139).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/pantry/pantry_item_card.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

class ExpiringSoonBox extends StatefulWidget {
  const ExpiringSoonBox({
    super.key,
    required this.items,
    required this.onShowRecipes,
  });

  final List<PantryItem> items;
  final VoidCallback onShowRecipes;

  @override
  State<ExpiringSoonBox> createState() => _ExpiringSoonBoxState();
}

class _ExpiringSoonBoxState extends State<ExpiringSoonBox> {
  bool _open = true;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final margin = AppDimensions.layoutMarginOf(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 0, margin, AppDimensions.space16),
      child: ButleryCardSurface(
        edgeColor: AppModeColors.actionPrimary(cs.brightness),
        edgeWidth: AppDimensions.borderWidthThick,
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(cs, l10n.pantrySectionExpiring),
            if (_open)
              for (final item in widget.items)
                PantryItemCard(
                  key: ValueKey(item.id),
                  item: item,
                  compact: true,
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space16,
                AppDimensions.space8,
                AppDimensions.space16,
                AppDimensions.space12,
              ),
              child: ActionButtons.outlinedButton(
                context,
                key: const ValueKey('pantry-show-recipes'),
                label: l10n.pantryShowRecipes,
                onPressed: widget.onShowRecipes,
                isExpanded: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading(ColorScheme cs, String title) => Semantics(
    label: '$title, ${widget.items.length}',
    button: true,
    header: true,
    expanded: _open,
    onTap: _toggle,
    excludeSemantics: true,
    child: Material(
      type: MaterialType.transparency,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: _toggle,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
            child: Row(
              children: [
                ButleryIcon(
                  ButleryIcons.clock,
                  color: cs.onSurface,
                  size: AppDimensions.iconSizeM,
                ),
                const SizedBox(width: AppDimensions.space12),
                Expanded(
                  child: WholeWordText(title, style: AppTextStyles.titleMedium),
                ),
                ButleryIcon(
                  _open ? ButleryIcons.chevronUp : ButleryIcons.chevronDown,
                  color: cs.onSurfaceVariant,
                  size: AppDimensions.iconSizeS,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
