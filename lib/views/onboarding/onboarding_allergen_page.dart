/// Allergen selection page for the onboarding wizard.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/consent/own_allergen_consent.dart';
import 'package:butlery/widgets/consent/usually_free_sheet.dart';
import 'package:butlery/widgets/onboarding/onboarding_parts.dart';

class OnboardingAllergenPage extends StatelessWidget {
  const OnboardingAllergenPage({super.key});

  /// Every allergen Settings offers, from the same list, so none is hidden
  /// behind a toggle in the first step.
  static final List<String> _allAllergens = [
    ...AllergenPreferenceOptions.primaryAllergenKeys,
    ...AllergenPreferenceOptions.extendedAllergenKeys,
  ];

  static String _allergenLabel(BuildContext context, String key) =>
      allergenLabel(context.l10n, key);

  static Future<void> _toggle(
    BuildContext context,
    OnboardingViewModel viewModel,
    String key,
  ) async {
    final isFirst = !viewModel.hasAllergenConsent;
    if (isFirst) {
      if (!await OwnAllergenConsent.ask(context) || !context.mounted) return;
      viewModel.grantAllergenConsent();
    }
    viewModel.toggleAllergen(key);
    if (isFirst) await UsuallyFreeSheet.show(context);
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<OnboardingViewModel>();
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;

    final selected = [
      for (final key in _allAllergens)
        if (viewModel.isAllergenSelected(key)) _allergenLabel(context, key),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OnboardingIntro(
            title: l10n.onboardingAllergenTitle,
            description: l10n.onboardingAllergenDescription,
          ),
          const SizedBox(height: AppDimensions.space16),
          Wrap(
            spacing: AppDimensions.space8,
            runSpacing: AppDimensions.space8,
            children: [
              for (final key in _allAllergens)
                ButleryChoiceChip(
                  key: ValueKey('onboarding.allergen.$key'),
                  label: _allergenLabel(context, key),
                  selected: viewModel.isAllergenSelected(key),
                  onSelected: (_) => _toggle(context, viewModel, key),
                ),
            ],
          ),
          if (selected.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space16),
            Semantics(
              liveRegion: true,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: l10n.onboardingAllergenSelectedCount(
                        selected.length,
                      ),
                      style: AppTextStyles.labelLarge,
                    ),
                    TextSpan(text: ': ${selected.join(', ')}'),
                  ],
                ),
                style: AppTextStyles.bodyMedium.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppDimensions.space16),
          Text(
            l10n.onboardingAllergenNote,
            style: AppTextStyles.bodyMedium.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
