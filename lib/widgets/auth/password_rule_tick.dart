import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/validators/password_rule.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';

/// The password rule under a new-password field, with a tick that appears as
/// soon as what is typed satisfies [PasswordRule.accepts]. The text always
/// stands; only the tick follows the field, so the rule is read before the
/// first key and never replaced by an error.
class PasswordRuleTick extends StatelessWidget {
  const PasswordRuleTick({required this.controller, super.key});

  static const Key tickKey = ValueKey('passwordRule.tick');

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final met = PasswordRule.accepts(value.text);
        return Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space8),
          child: Semantics(
            liveRegion: true,
            value: met ? context.l10n.passwordRuleMet : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (met)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppDimensions.space8,
                      top: AppDimensions.space4,
                    ),
                    child: ButleryIcon(
                      ButleryIcons.check,
                      key: tickKey,
                      size: AppDimensions.iconSizeS,
                      color: context.modeColors.success,
                    ),
                  ),
                Expanded(
                  child: Text(
                    context.l10n.passwordRuleHint,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
