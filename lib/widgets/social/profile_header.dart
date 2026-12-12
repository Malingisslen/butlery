// lib/widgets/social/profile_header.dart
//
// A friend's profile and a public
// profile both draw it, so the two pages cannot drift apart.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/buttons/saffron_round_button.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// One figure of a person: "14" and "vänner".
class ProfileStat {
  const ProfileStat({required this.value, required this.label});

  final int value;
  final String label;
}

/// How the figures sit under the bio.
enum ProfileStatsLayout {
  /// Each figure large over its label, side by side (a friend's profile).
  stacked,

  /// One running line, the figures in bold ("8 vänner · 12 publika recept").
  inline,
}

class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    required this.displayName,
    required this.stats,
    this.avatarUrl,
    this.subline,
    this.bio,
    this.statsLayout = ProfileStatsLayout.stacked,
    this.action,
    this.avatar,
    super.key,
  });

  final String displayName;
  final String? avatarUrl;

  /// Drawn instead of the circle made from [avatarUrl], such as a picture
  /// that is picked but not uploaded yet.
  final Widget? avatar;

  /// "Vänner sedan mars 2026" or "@lovisalagar · medlem sedan 2025".
  final String? subline;

  /// Shown only when it has text.
  final String? bio;

  final List<ProfileStat> stats;
  final ProfileStatsLayout statsLayout;

  /// The page's one action, drawn half over the band's lower edge at the end
  /// of the line, with a paper rim so it reads as its own object.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final margin = ButleryTopBar.sideMargin(context);
    final hasBio = bio != null && bio!.isNotEmpty;
    // The band runs edge to edge under the light top bar; the figures
    // sit on paper below it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            ColoredBox(
              color: cs.primary,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  margin,
                  AppDimensions.space16,
                  margin,
                  AppDimensions.space16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        avatar ??
                            AvatarCircle(
                              imageUrl: avatarUrl,
                              displayName: displayName,
                              size: AvatarCircleSize.header,
                              tone: AvatarCircleTone.onInk,
                            ),
                        const SizedBox(width: AppDimensions.space16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: WholeWordText(
                                  displayName,
                                  style: AppTextStyles.headlineMedium.copyWith(
                                    color: cs.onPrimary,
                                  ),
                                  maxLines: 2,
                                ),
                              ),
                              if (subline != null)
                                Text(
                                  subline!,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: AppModeColors.textSecondaryOnInk(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (hasBio) ...[
                      const SizedBox(height: AppDimensions.space16),
                      Text(
                        bio!,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (action != null)
              PositionedDirectional(
                end: margin,
                bottom:
                    -(SaffronRoundButton.diameter / 2 + AppDimensions.space4),
                child: ButleryDisc(
                  borderColor: cs.surface,
                  borderWidth: AppDimensions.space4,
                  paintOnly: true,
                  child: action,
                ),
              ),
          ],
        ),
        if (stats.isNotEmpty)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              margin,
              AppDimensions.space16,
              margin,
              0,
            ),
            child: statsLayout == ProfileStatsLayout.stacked
                ? _StackedStats(stats: stats)
                : _InlineStats(stats: stats),
          ),
      ],
    );
  }
}

class _StackedStats extends StatelessWidget {
  const _StackedStats({required this.stats});

  final List<ProfileStat> stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: AppDimensions.space24),
          Semantics(
            container: true,
            label: '${stats[i].value} ${stats[i].label}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${stats[i].value}',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: cs.onSurface,
                  ),
                ),
                Text(
                  stats[i].label,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _InlineStats extends StatelessWidget {
  const _InlineStats({required this.stats});

  final List<ProfileStat> stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant);
    return Text.rich(
      TextSpan(
        style: muted,
        children: [
          for (var i = 0; i < stats.length; i++) ...[
            if (i > 0) const TextSpan(text: ' · '),
            TextSpan(
              text: '${stats[i].value}',
              style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
            ),
            TextSpan(text: ' ${stats[i].label}'),
          ],
        ],
      ),
    );
  }
}
