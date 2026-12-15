// lib/widgets/social/groups/group_members_summary.dart
//
// The folded members of a group: a row of avatars with "+N" for the rest, and
// a chevron that opens the full list. The page owns whether it is open.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';

class GroupMembersSummary extends StatelessWidget {
  const GroupMembersSummary({
    super.key,
    required this.members,
    required this.expanded,
    required this.onTap,
  });

  /// How many faces fit before the rest are counted as "+N".
  static const int maxFaces = 5;

  final List<UserProfile> members;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shown = members.take(maxFaces).toList(growable: false);
    final rest = members.length - shown.length;

    return Semantics(
      container: true,
      button: true,
      expanded: expanded,
      label: context.l10n.groupMemberCount(members.length),
      hint: context.l10n.a11yRecipeAboutToggle,
      onTap: onTap,
      excludeSemantics: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space8,
              ),
              child: Row(
                children: [
                  if (!expanded)
                    Expanded(
                      child: Wrap(
                        spacing: AppDimensions.space8,
                        runSpacing: AppDimensions.space8,
                        children: [
                          for (final member in shown)
                            AvatarCircle(
                              displayName: member.displayName,
                              imageUrl: member.avatarUrl,
                            ),
                          if (rest > 0) AvatarCircle(glyph: '+$rest'),
                        ],
                      ),
                    )
                  else
                    const Spacer(),
                  const SizedBox(width: AppDimensions.space8),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: AppMotion.micro.respectingMotion(context),
                    curve: AppMotion.curve,
                    child: ButleryIcon(
                      ButleryIcons.chevronDown,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
