// lib/widgets/common/share_dialog/share_mode_selection.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

class ShareModeSelection {
  static Widget build(
    BuildContext context,
    ShareMode selectedMode,
    ShareContentType contentType,
    bool supportsRealtimeSharing,
    Function(ShareMode) onModeChanged,
  ) {
    if (!supportsRealtimeSharing) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.shareMethod,
          style: AppTextStyles.titleBold,
        ),
        const SizedBox(height: AppDimensions.space8),
        _option(
          context,
          selectedMode: selectedMode,
          onModeChanged: onModeChanged,
          mode: ShareMode.staticCopy,
          title: context.l10n.shareStaticCopy,
          description: context.l10n.shareStaticCopyDescription,
        ),
        const SizedBox(height: AppDimensions.space8),
        _option(
          context,
          selectedMode: selectedMode,
          onModeChanged: onModeChanged,
          mode: ShareMode.realtime,
          title: context.l10n.shareRealtimeSharing,
          description: contentType == ShareContentType.shoppingList
              ? context.l10n.shareRealtimeShoppingDescription
              : context.l10n.shareRealtimeSharingDescription,
        ),
        const SizedBox(height: AppDimensions.space32),
      ],
    );
  }

  /// A white card with no edge; the ring with a dot marks the chosen one.
  static Widget _option(
    BuildContext context, {
    required ShareMode selectedMode,
    required Function(ShareMode) onModeChanged,
    required ShareMode mode,
    required String title,
    required String description,
  }) {
    final cs = Theme.of(context).colorScheme;
    final chosen = selectedMode == mode;
    return Semantics(
      label: context.l10n.a11yShareModeOption,
      button: true,
      selected: chosen,
      child: ButleryCardSurface(
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: () => onModeChanged(mode),
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Row(
                  children: [
                    ButleryIcon(
                      chosen ? ButleryIcons.circleDot : ButleryIcons.circle,
                      color: chosen ? cs.onSurface : null,
                    ),
                    const SizedBox(width: AppDimensions.space8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppTextStyles.contentTitle),
                          const SizedBox(height: AppDimensions.space4),
                          Text(
                            description,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: cs.onSurfaceVariant,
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
