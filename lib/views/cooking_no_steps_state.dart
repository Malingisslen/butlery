part of 'cooking_mode_view.dart';

/// A recipe without steps: a
/// title, a line saying what is missing, "Skriv stegen" and — when there are
/// ingredients — "Till inköpslistan".
///
/// On someone else's recipe the first action is "Spara min kopia" in the
/// same place and style (Q6-05 = C, produktbeslut 2026-09-27), and the line
/// says the steps are written in the copy: the recipe itself is never the
/// user's to edit.
///
/// Colours on the cooking base (ink #24382C light, paper text
/// on both): "Skriv stegen" is paper filled with ink text (cs.onPrimary /
/// cs.primary, the same in both modes), "Till inköpslistan" is outlined in
/// sage #93A48D (delivered as the dark text.disabled member) with paper text.
class CookingNoStepsState extends StatelessWidget {
  const CookingNoStepsState({
    super.key,
    required this.hasIngredients,
    this.copyInsteadOfEdit = false,
    required this.onWriteSteps,
    required this.onToShoppingList,
    required this.onClose,
    this.swaps = const [],
    this.guestVerdict,
    this.householdVerdict,
  });

  final bool hasIngredients;

  /// The dish's swaps: one on a person's portion is said here too.
  final List<ShownSwap> swaps;

  /// What the dish is to a party's guests.
  final GuestDishVerdict? guestVerdict;

  /// What the dish is to the household's tracked allergens.
  final HouseholdCookingVerdict? householdVerdict;

  /// Q6-05 = C: "Spara min kopia" in place of "Skriv stegen".
  final bool copyInsteadOfEdit;

  /// Called by the first action, whichever it is named.
  final VoidCallback onWriteSteps;
  final VoidCallback onToShoppingList;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: cookingBase(cs),
      body: FocusRingSurface(
        brightness: Brightness.dark,
        child: SafeArea(
          child: Stack(
            children: [
              Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.space8),
                  child: ColoredBox(
                    color: cs.onPrimary,
                    child: TappableWrapper(
                      onTap: onClose,
                      semanticLabel: l10n.a11yCookingModeClose,
                      child: ButleryIcon(
                        ButleryIcons.x,
                        color: cs.primary,
                        size: AppDimensions.iconSizeM,
                      ),
                    ),
                  ),
                ),
              ),
              ButleryPageBody.centered(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppDimensions.space32),
                    child: SizedBox(
                      width: double.infinity,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CookingGuestNeeds(
                            guestVerdict,
                            householdVerdict: householdVerdict,
                          ),
                          CookingPortionApart(swaps),
                          ExcludeSemantics(
                            child: ButleryIcon(
                              ButleryIcons.utensils,
                              color: cs.onPrimary,
                              size: AppDimensions.iconSizeXl,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space16),
                          Semantics(
                            header: true,
                            child: Text(
                              l10n.cookingNoStepsTitle,
                              textAlign: TextAlign.center,
                              style: AppTextStyles.headlineSmall.copyWith(
                                color: cs.onPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space8),
                          Text(
                            switch ((copyInsteadOfEdit, hasIngredients)) {
                              (true, true) => l10n.cookingNoStepsBodyOthers,
                              (true, false) =>
                                l10n.cookingNoStepsBodyOthersNoIngredients,
                              (false, true) => l10n.cookingNoStepsBody,
                              (false, false) =>
                                l10n.cookingNoStepsBodyNoIngredients,
                            },
                            textAlign: TextAlign.center,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: cs.onPrimary,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space24),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: AppDimensions.space8,
                            runSpacing: AppDimensions.space8,
                            children: [
                              ActionButtons.actionButton(
                                context,
                                key: ValueKey(
                                  copyInsteadOfEdit
                                      ? 'cooking-no-steps-save-copy'
                                      : 'cooking-no-steps-write',
                                ),
                                style: ActionButtonStyle.onInk,
                                onPressed: onWriteSteps,
                                label: copyInsteadOfEdit
                                    ? l10n.cookingNoStepsSaveCopy
                                    : l10n.cookingNoStepsWrite,
                              ),
                              if (hasIngredients)
                                ActionButtons.actionButton(
                                  context,
                                  key: const ValueKey(
                                    'cooking-no-steps-shopping',
                                  ),
                                  style: ActionButtonStyle.outlinedOnInk,
                                  onPressed: onToShoppingList,
                                  label: l10n.cookingNoStepsShopping,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
