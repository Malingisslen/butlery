import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// Someone whose action is waiting, drawn as a small avatar in the row.
class RecipeWaitingPerson {
  const RecipeWaitingPerson({required this.name, this.imageUrl});

  final String name;
  final String? imageUrl;
}

/// The one notice row under the recipe's facts. It only counts and points; the
/// sheet it opens lists what waits and carries the actions.
class RecipeWaitingRow extends StatelessWidget {
  const RecipeWaitingRow({
    super.key,
    required this.count,
    required this.onTap,
    this.people = const [],
  });

  final int count;
  final VoidCallback onTap;

  /// Up to [maxPeople] are drawn, overlapping, before the chevron.
  final List<RecipeWaitingPerson> people;

  static const rowKey = ValueKey('recipeWaiting.row');
  static const maxPeople = 3;

  static const double _ring = 2;
  static const double _disc = 26 + 2 * _ring;
  static const double _overlap = 8;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final brightness = Theme.of(context).brightness;
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final shown = people.take(maxPeople).toList();
    return Padding(
      key: rowKey,
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: Semantics(
        label: l.a11yRecipeWaitingRowOpen,
        button: true,
        child: ButleryOutlinedBox(
          color: cs.surface,
          borderColor: cs.outlineVariant,
          radius: AppDimensions.radiusControl,
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: PressFill(
              surface: PressSurface.raised,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.minTouchTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space12,
                      vertical: AppDimensions.space8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.recipeWaitingRow(count),
                            style: AppTextStyles.captionBase.copyWith(
                              color: AppModeColors.textBody(brightness),
                            ),
                          ),
                        ),
                        if (shown.isNotEmpty) ...[
                          _overlapped(cs, shown),
                          const SizedBox(width: AppDimensions.space8),
                        ],
                        ButleryIcon(
                          ButleryIcons.arrowRight,
                          color: AppModeColors.textBody(brightness),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlapped(ColorScheme cs, List<RecipeWaitingPerson> shown) {
    return ExcludeSemantics(
      child: SizedBox(
        width: _disc + (shown.length - 1) * (_disc - _overlap),
        height: _disc,
        child: Stack(
          children: [
            for (var i = 0; i < shown.length; i++)
              PositionedDirectional(
                start: i * (_disc - _overlap),
                // The paper ring keeps neighbours apart where they overlap.
                child: ButleryOutlinedBox(
                  radius: AppDimensions.radiusPill,
                  borderColor: cs.surface,
                  borderWidth: _ring,
                  child: AvatarCircle(
                    displayName: shown[i].name,
                    imageUrl: shown[i].imageUrl,
                    size: AvatarCircleSize.inline,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
