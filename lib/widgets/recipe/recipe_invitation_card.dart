import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/time_format_utils.dart';
import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/recipe/recipe_initial_plate.dart';

/// One recipe invitation that waits for an answer (BUT-2660). It names whose
/// recipe it is, never who sent the row. While [busy] both buttons are off and
/// the answer being given shows progress.
class RecipeInvitationCard extends StatelessWidget {
  const RecipeInvitationCard({
    required this.invitation,
    required this.busy,
    required this.onAccept,
    required this.onDecline,
    required this.onReport,
    required this.onBlock,
    super.key,
  });

  final ReceivedRecipeInvitation invitation;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onReport;
  final VoidCallback onBlock;

  static const double _plateSize = 48;

  static String ownerNameOf(
    BuildContext context,
    ReceivedRecipeInvitation invitation,
  ) {
    final name = invitation.ownerDisplayName.trim();
    return name.isEmpty ? context.l10n.listInvitationUnknownSender : name;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final secondary = AppTextStyles.bodySmall.copyWith(
      color: cs.onSurfaceVariant,
    );
    final facts = [
      if (invitation.timeMinutes case final minutes? when minutes > 0)
        TimeFormatUtils.formatCookingTime(minutes),
      if (invitation.portions case final portions? when portions > 0)
        '$portions ${l10n.recipePortionAbbreviation}',
    ].join(' · ');
    final message = invitation.message?.trim();
    final group = invitation.viaGroupName?.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space8),
      child: ButleryCardSurface(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppDimensions.space16,
          AppDimensions.space8,
          AppDimensions.space8,
          AppDimensions.space8,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppDimensions.space8),
                    child: SizedBox.square(
                      dimension: _plateSize,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusControl,
                        ),
                        child: _picture(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppDimensions.space12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppDimensions.space8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            invitation.recipeTitle,
                            style: AppTextStyles.titleBold,
                          ),
                          if (facts.isNotEmpty) Text(facts, style: secondary),
                          if (group != null && group.isNotEmpty)
                            Text(group, style: secondary),
                        ],
                      ),
                    ),
                  ),
                  AppIconButton(
                    key: ValueKey('recipe-invitation-more-${invitation.id}'),
                    icon: ButleryIcons.moreVertical,
                    semanticLabel: l10n.listInvitationMoreActions,
                    onPressed: busy ? null : () => _openMenu(context),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  top: AppDimensions.space8,
                  end: AppDimensions.space8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.recipeInvitationBody(
                        ownerNameOf(context, invitation),
                      ),
                      style: AppTextStyles.bodyMedium,
                    ),
                    if (message != null && message.isNotEmpty) ...[
                      const SizedBox(height: AppDimensions.space8),
                      Text('”$message”', style: secondary),
                    ],
                  ],
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: AppDimensions.space8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ActionButtons.textButton(
                      context,
                      label: l10n.commonDecline,
                      onPressed: busy ? null : onDecline,
                    ),
                    ActionButtons.primaryButton(
                      context,
                      label: l10n.recipeInvitationAccept,
                      onPressed: busy ? null : onAccept,
                      isLoading: busy,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(BuildContext context) {
    final url = invitation.recipeImageUrl;
    return url == null || url.isEmpty
        ? RecipeInitialPlate(
            title: invitation.recipeTitle,
            letterSize: _plateSize * 0.5,
            color: RecipeInitialPlate.onCard(context),
          )
        : SimpleImageWidget(
            imageUrl: url,
            fit: BoxFit.cover,
            config: ImageConfig.thumbnail(),
          );
  }

  void _openMenu(BuildContext context) {
    showButleryListSheet<void>(
      context,
      title: invitation.recipeTitle,
      rows: (sheetContext) => [
        ButleryListRow(
          leading: ButleryIcons.flag,
          label: context.l10n.recipeInvitationReport,
          onTap: () {
            Navigator.of(sheetContext).pop();
            onReport();
          },
        ),
        ButleryListRow.danger(
          label: context.l10n.listInvitationBlockSender(
            ownerNameOf(context, invitation),
          ),
          onTap: () {
            Navigator.of(sheetContext).pop();
            onBlock();
          },
        ),
      ],
    );
  }
}
