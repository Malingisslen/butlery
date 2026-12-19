import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// Handle bar and title row of the "Mallar och sparade menyer" sheet.
class SavedMenusSheetHeader extends StatelessWidget {
  const SavedMenusSheetHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: AppDimensions.iconSizeXl,
          height: AppDimensions.space4,
          margin: const EdgeInsets.symmetric(vertical: AppDimensions.space12),
          decoration: BoxDecoration(
            color: AppModeColors.textDisabled(Theme.of(context).brightness),
            borderRadius: BorderRadius.circular(AppDimensions.space4),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space12,
          ),
          child: Row(
            children: [
              ButleryIcon(
                ButleryIcons.folder,
                size: AppDimensions.iconSizeM,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              const SizedBox(width: AppDimensions.space4),
              Flexible(
                child: Text(
                  context.l10n.weekTemplatesAndSavedMenus,
                  style: AppTextStyles.headlineSmall,
                ),
              ),
              const Spacer(),
              ButleryTextButton(
                label: context.l10n.commonClose,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
