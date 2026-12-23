// lib/views/social/collaborative_shopping/collaborative_shopping_header.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/avatar_stack.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/collaborative_shopping/collaborative_shopping_people.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/core/utils/stored_display_name.dart';

/// Under the title: the count line with the people, the progress rule, and
/// the description and who is shopping when there is something to say.
class CollaborativeShoppingHeader extends StatelessWidget {
  final CollaborativeShoppingViewModel viewModel;

  const CollaborativeShoppingHeader({
    super.key,
    required this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = viewModel.totalItems;
    final grey = AppTextStyles.captionBase.copyWith(
      color: cs.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space4,
        AppDimensions.layoutMargin,
        AppDimensions.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPeopleLine(context, grey),
          if (total > 0) ...[
            const SizedBox(height: AppDimensions.space8),
            ButleryProgressRule(
              key: const ValueKey('collaborativeShopping.progress'),
              value: viewModel.completedItems / total,
              color: cs.onSurface,
              track: cs.outlineVariant,
            ),
          ],
          if (viewModel.hasDescription) ...[
            const SizedBox(height: AppDimensions.space8),
            Text(
              viewModel.listDescription,
              style: AppTextStyles.bodyMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (viewModel.hasActiveShoppers) ...[
            const SizedBox(height: AppDimensions.space4),
            _buildPresenceSection(context),
          ],
        ],
      ),
    );
  }

  Widget _buildPeopleLine(BuildContext context, TextStyle style) {
    final l10n = context.l10n;
    final total = viewModel.totalItems;
    final line = Semantics(
      liveRegion: true,
      child: Text(
        [
          total == 0
              ? l10n.shoppingRootLineEmptyShort
              : l10n.shoppingRootLineShort(viewModel.completedItems, total),
          ?_sharedWith(context),
        ].join(' · '),
        key: const ValueKey('collaborativeShopping.countLine'),
        style: style,
      ),
    );
    final avatars = AvatarStack(
      names: viewModel.participantNames,
      extra: viewModel.participantsWithoutName,
    );
    // The line beside the avatars is left with a word's width at large text,
    // so it takes its own line there.
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          avatars,
          const SizedBox(height: AppDimensions.space4),
          line,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: line),
        const SizedBox(width: AppDimensions.space8),
        avatars,
      ],
    );
  }

  String? _sharedWith(BuildContext context) {
    final names = viewModel.otherParticipantNames;
    final unnamed = viewModel.otherParticipantsWithoutName;
    final l10n = context.l10n;
    if (names.isEmpty) {
      return unnamed == 0 ? null : l10n.shoppingSharedWithCount(unnamed);
    }
    return unnamed == 0
        ? l10n.shoppingSharedWith(names.join(', '))
        : l10n.shoppingSharedWithAndMore(names.join(', '), unnamed);
  }

  /// BUT-238: "Anna handlar nu" + green dot per active peer.
  Widget _buildPresenceSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shoppers = viewModel.activeShoppers;
    return Wrap(
      spacing: AppDimensions.space4,
      runSpacing: AppDimensions.space4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final shopper in shoppers)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ButleryDisc(
                size: AppDimensions.statusDotSize,
                color: cs.onSurface,
              ),
              const SizedBox(width: AppDimensions.space4),
              Text(
                context.l10n.handlarNu(
                  storedNameOr(
                    shopper['displayName'] as String?,
                    context.l10n.shoppingUnknownUser,
                  ),
                ),
                style: AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
