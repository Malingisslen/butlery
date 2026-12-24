/// The household as tappable person chips in "Vilka äter?". A chip whose
/// person avoids something the dish contains gets a red edge and a warning
/// icon, so the conflict is visible before the user reads the line below.
/// A person away on a trip that day is a locked chip saying so (hushållet
/// del 5b): the trip decides, not the sheet.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

class EaterChipRow extends StatelessWidget {
  const EaterChipRow({
    super.key,
    required this.roster,
    required this.initials,
    required this.ticked,
    required this.conflicting,
    required this.onToggle,
    this.locked = const {},
  });

  final List<HouseholdRosterMember> roster;
  final List<String> initials;
  final Set<String> ticked;

  /// Member ids ticked right now whose person avoids what the dish contains.
  final Set<String> conflicting;
  final ValueChanged<String> onToggle;

  /// Member ids away on a trip: shown as "Bortrest", not selectable.
  final Set<String> locked;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppDimensions.space8,
      runSpacing: AppDimensions.space8,
      children: [
        for (var i = 0; i < roster.length; i++)
          _EaterChip(
            member: roster[i],
            initials: initials[i],
            selected:
                ticked.contains(roster[i].memberId) &&
                !locked.contains(roster[i].memberId),
            conflict: conflicting.contains(roster[i].memberId),
            onTap: locked.contains(roster[i].memberId)
                ? null
                : () => onToggle(roster[i].memberId),
          ),
      ],
    );
  }
}

class _EaterChip extends StatelessWidget {
  const _EaterChip({
    required this.member,
    required this.initials,
    required this.selected,
    required this.conflict,
    required this.onTap,
  });

  final HouseholdRosterMember member;
  final String initials;
  final bool selected;
  final bool conflict;

  /// Null for a person away on a trip: the chip is locked.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final away = onTap == null;
    final edge = conflict
        ? cs.error
        : selected
        ? cs.onSurface
        : cs.outline;
    final ink = selected ? cs.onPrimary : cs.onSurface;
    return Semantics(
      button: !away,
      toggled: away ? null : selected,
      label: away ? null : context.l10n.a11yToggleDiner,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: selected ? PressSurface.ink : PressSurface.raised,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
            child: ButleryOutlinedBox(
              // The chip colours (U-05): light green, ink when chosen.
              color: selected ? cs.primary : cs.surfaceContainerHighest,
              borderColor: edge,
              // The ring is what sets a chosen chip apart in dark mode.
              borderWidth: conflict
                  ? AppDimensions.borderWidthThick
                  : selected
                  ? AppDimensions.borderWidthEmphasis
                  : AppDimensions.borderWidthStandard,
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space12,
                vertical: AppDimensions.space4,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FamilyAvatar(
                    name: member.displayName,
                    initials: initials,
                    color: parseAvatarColor(context, member.avatarColor),
                    size: AppDimensions.familyAvatarCompactSize,
                    round: true,
                  ),
                  const SizedBox(width: AppDimensions.space8),
                  Text(
                    member.displayName,
                    style: AppTextStyles.labelLargeBold.copyWith(
                      color: ink,
                    ),
                  ),
                  if (away) ...[
                    const SizedBox(width: AppDimensions.space8),
                    Text(
                      context.l10n.menuEatersTraveller,
                      style: AppTextStyles.labelMedium.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (conflict) ...[
                    const SizedBox(width: AppDimensions.space8),
                    ExcludeSemantics(
                      child: ButleryIcon(
                        ButleryIcons.triangleAlert,
                        size: AppDimensions.iconSize18,
                        color: selected ? ink : cs.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
