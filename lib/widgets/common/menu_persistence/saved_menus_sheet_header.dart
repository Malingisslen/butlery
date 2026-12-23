import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// Title row of the "Mallar och sparade menyer" sheet.
class SavedMenusSheetHeader extends StatelessWidget {
  const SavedMenusSheetHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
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
              Expanded(
                child: Text(
                  context.l10n.weekTemplatesAndSavedMenus,
                  style: AppTextStyles.headlineSmall,
                ),
              ),
              const SizedBox(width: AppDimensions.space8),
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
