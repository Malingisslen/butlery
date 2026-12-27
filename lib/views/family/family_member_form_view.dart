import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/viewmodels/family/min_familj_viewmodel.dart';
import 'package:butlery/views/family/family_form_parts.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/views/family/profile_colors.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_checkbox_grid.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';

/// Add or edit a non-account family member, with the two-tier GDPR consent UX:
/// a required guardian consent for a minor (Art. 6) and a *separate, optional*
/// explicit consent for allergen health data (Art. 9), plus one-tap withdrawal.
class FamilyMemberFormView extends StatefulWidget {
  final DinerProfile? existing;

  const FamilyMemberFormView({super.key, this.existing});

  @override
  State<FamilyMemberFormView> createState() => _FamilyMemberFormViewState();
}

class _FamilyMemberFormViewState extends State<FamilyMemberFormView> {
  late final MinFamiljViewModel _vm;
  late final TextEditingController _name;
  late final String _initialSnapshot;
  late String _color;
  late DinerAgeBand _band;
  late bool _guardianConsent;
  late bool _allergenConsent;

  /// A guardian of a profile consented under the menu-only wording (v1)
  /// ticking the shopping-list text (BUT-2494). Never pre-ticked.
  bool _allergenConsentRenewed = false;

  /// The stored allergen consent predates the wording that names the
  /// shopping list, so the form offers the new text as its own tick.
  bool get _offersRenewal {
    final e = _existing;
    return e != null &&
        e.hasAllergenConsent &&
        !e.allergensCoverShoppingList &&
        _allergenConsent;
  }

  /// Sections the person opened; guardian consent also stays open while it
  /// is required and not given, so Spara is never disabled by a hidden tick.
  final Set<String> _opened = {};

  bool get _storedConsentCanRenew {
    final e = _existing;
    return e != null && e.hasAllergenConsent && !e.allergensCoverShoppingList;
  }

  /// The stored profile, as [_withdraw] left it: a consent given again after a
  /// withdrawal is a new one, with its own date and giver.
  late DinerProfile? _existing;

  late Set<String> _allergens;
  late Set<String> _diets;
  late Set<String> _dislikes;

  /// Common disliked ingredients offered as quick-pick chips. A soft
  /// meal-planning preference (not health data), so labels live here as plain
  /// data — the same pattern as [AllergenPreferenceOptions]. Keys are the
  /// lowercase Swedish token stored on the profile; values are the chip labels.
  static const Map<String, String> _dislikeOptions = {
    'svamp': 'Svamp',
    'lök': 'Lök',
    'vitlök': 'Vitlök',
    'oliver': 'Oliver',
    'koriander': 'Koriander',
    'tomat': 'Tomat',
    'paprika': 'Paprika',
    'aubergine': 'Aubergine',
    'rödbetor': 'Rödbetor',
    'blåmögelost': 'Blåmögelost',
    'lever': 'Lever',
    'inlagd sill': 'Inlagd sill',
    'chili': 'Chili',
    'russin': 'Russin',
  };

  bool get _isEdit => _existing != null;
  bool get _isMinor => _band.isMinor;
  bool get _hasSensitive => _allergens.isNotEmpty || _diets.isNotEmpty;

  bool get _canSave {
    if (_name.text.trim().isEmpty) return false;
    if (_isMinor && !_guardianConsent) return false;
    if (_hasSensitive && !_allergenConsent) return false;
    return true;
  }

  @override
  void initState() {
    super.initState();
    _vm = MinFamiljViewModel()..load();
    final stored = widget.existing;
    // Only a minor's guardian can have consented, so what an adult's profile
    // still holds counts as nothing here and goes at the next save (BUT-2724).
    final e = _existing = stored == null || stored.isMinor
        ? stored
        : stored.copyWith(allergenPreferences: null, guardianConsent: null);
    _name = TextEditingController(text: (e?.name).orEmpty())
      ..addListener(() => setState(() {}));
    _color = canonicalProfileColor(e?.avatarColor ?? kProfileColors.first);
    _band =
        e?.ageBand ?? (_vm.isTeen ? DinerAgeBand.adult : DinerAgeBand.child);
    _allergens = {...?e?.allergenPreferences?.trackedAllergens};
    _diets = {...?e?.allergenPreferences?.trackedDietary};
    _dislikes = {...?e?.dislikedIngredients};
    // Never pre-ticked for a new member; reflects the stored state on edit.
    _guardianConsent = e?.guardianConsent != null;
    _allergenConsent = e?.hasAllergenConsent ?? false;
    _initialSnapshot = _snapshot();
  }

  String _snapshot() => [
    _name.text.trim(),
    _color,
    _band.name,
    _guardianConsent,
    _allergenConsent,
    _allergenConsentRenewed,
    ([..._allergens]..sort()).join(','),
    ([..._diets]..sort()).join(','),
    ([..._dislikes]..sort()).join(','),
  ].join('|');

  bool get _dirty => _snapshot() != _initialSnapshot;

  /// Nobody can consent for another adult, so the allergens go when a child
  /// becomes one. Asked first: the menu stops keeping the food safe for them.
  Future<void> _changeBand(DinerAgeBand band) async {
    if (!band.isMinor && _hasSensitive) {
      final l10n = context.l10n;
      final confirmed =
          await ConfirmationDialogs.showDestructiveConfirmationDialog(
            context,
            title: l10n.familyAdultSwitchTitle,
            message: l10n.familyAdultSwitchBody,
            confirmText: l10n.familyAdultSwitchConfirm,
            cancelText: l10n.commonCancel,
          );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _band = band;
      if (!band.isMinor) {
        _allergens = {};
        _diets = {};
        _allergenConsent = false;
        _allergenConsentRenewed = false;
      }
    });
  }

  Future<void> _confirmLeave() async {
    final discard = await CommonDialogActions.showUnsavedChangesConfirmation(
      context: context,
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _name.dispose();
    _vm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_vm.householdId == null) {
      await _vm.load();
    }
    final ok = await _vm.saveFamilyMember(
      existing: _existing,
      name: _name.text,
      ageBand: _band,
      avatarColor: _color,
      guardianConsentGiven: _guardianConsent,
      allergenConsentGiven: _allergenConsent,
      allergenConsentRenewed: _offersRenewal && _allergenConsentRenewed,
      allergenKeys: _allergens,
      dietaryKeys: _diets,
      dislikedKeys: _dislikes,
    );
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _withdraw() async {
    final e = _existing;
    if (e == null) return;
    final ok = await _vm.withdrawAllergenConsent(e);
    if (ok && mounted) {
      setState(() {
        _existing = e.copyWith(
          allergenPreferences: null,
          guardianConsent: e.guardianConsent?.copyWith(
            includesAllergenConsent: false,
          ),
        );
        // A v1 profile's section is open only while it offers the renewal.
        _opened.add('allergens');
        _allergens = {};
        _diets = {};
        _allergenConsent = false;
        _allergenConsentRenewed = false;
      });
    }
  }

  Future<void> _delete() async {
    final e = _existing;
    if (e == null) return;
    final l10n = context.l10n;
    final confirmed =
        await ConfirmationDialogs.showDestructiveConfirmationDialog(
          context,
          title: l10n.familyDeleteConfirmTitle,
          message: l10n.familyDeleteConfirmBody,
          confirmText: l10n.familyDeleteMember,
          cancelText: l10n.commonCancel,
        );
    if (!confirmed || !mounted) return;
    final ok = await _vm.deleteFamilyMember(e);
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        return PopScope(
          canPop: !_dirty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: ButleryPage.undersida(
            // A subpage of Mitt hushåll. A form is a
            // focus mode, so the tab bar is not drawn (B-54).
            title: _isEdit ? l10n.familyEditTitle : l10n.familyAddTitle,
            backTo: l10n.familyTitle,
            showTabBar: false,
            // Spara and Ta bort stand fixed at the foot, as the sketch draws.
            bottomNavigationBar: _footer(context),
            // Top, not Center: a scroll view under loose constraints is only
            // as tall as a short form, and Center then pushed the form down
            // and left an empty band under the top bar (BUT-2261).
            body: SingleChildScrollView(
              padding: ButleryPageBody.margin(
                context,
                top: AppDimensions.space16,
                bottom: AppDimensions.space16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StyledInput(
                    label: l10n.familyNameLabel.toUpperCase(),
                    hint: l10n.familyNameHint,
                    controller: _name,
                  ),
                  const SizedBox(height: AppDimensions.space16),
                  _colorPicker(context),
                  const SizedBox(height: AppDimensions.space16),
                  _ageBandPicker(context),
                  const SizedBox(height: AppDimensions.space16),
                  if (_isMinor) ...[
                    _guardianConsentSection(context),
                    _allergenSection(context),
                  ],
                  _dislikesSection(context),
                  if (_isMinor && _existing?.guardianConsent != null)
                    _consentGivenInfo(context),
                  if (_vm.hasError) _errorBox(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _footer(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      child: Padding(
        padding: ButleryPageBody.margin(
          context,
          top: AppDimensions.space8,
          bottom: AppDimensions.space8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ActionButtons.primaryButton(
              context,
              label: l10n.commonSave,
              isExpanded: true,
              isLoading: _vm.isLoading,
              onPressed: _canSave ? _save : null,
            ),
            if (_isEdit)
              ButleryTextButton(
                onPressed: _delete,
                label: l10n.familyDeleteMember,
                tone: ButleryTextButtonTone.danger,
              ),
          ],
        ),
      ),
    );
  }

  Widget _colorPicker(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormFieldLabel(l10n.familyColorLabel),
        Wrap(
          spacing: AppDimensions.space8,
          runSpacing: AppDimensions.space8,
          children: [
            for (final (index, hex) in kProfileColors.indexed)
              ButleryTapTarget(
                semanticLabel: l10n.a11yColorSwatch(index + 1),
                selected: _color == hex,
                borderRadius: BorderRadius.circular(
                  AppDimensions.radiusControl,
                ),
                onTap: () => setState(() => _color = hex),
                // The ring stands off the swatch, so the picked one reads
                // as picked without hiding its colour.
                child: ButleryOutlinedBox(
                  width: AppDimensions.minTouchTarget,
                  height: AppDimensions.minTouchTarget,
                  padding: const EdgeInsets.all(AppDimensions.space4),
                  borderColor: _color == hex
                      ? cs.onSurface
                      : Colors.transparent,
                  borderWidth: AppDimensions.borderWidthThick,
                  radius: AppDimensions.radiusControl,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: parseAvatarColor(context, hex),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.space8,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _ageBandPicker(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormFieldLabel(l10n.familyAgeBandLabel),
        // A teenager can only enter an adult guest (BUT-2751).
        if (_vm.isTeen && !_isMinor)
          Text(
            toBeginningOfSentenceCase(ageBandLabel(l10n, _band)),
            style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
          )
        else
          UnderlineTabs<DinerAgeBand>(
            values: DinerAgeBand.values.reversed.toList(),
            selected: _band,
            labelOf: (band) => ageBandLabel(l10n, band),
            onChanged: _changeBand,
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space8),
          child: Text(
            _vm.isTeen ? l10n.familyChildrenAdultsOnly : l10n.familyAgeBandHint,
            style: AppTextStyles.captionText.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        if (!_isMinor)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: Text(
              l10n.familyAdultAllergenNote,
              style: AppTextStyles.captionText.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: AppDimensions.space16),
      ],
    );
  }

  /// The name to show in a consent sentence — the typed/edited name, or a
  /// neutral fallback so the sentence stays grammatical before the field is
  /// filled (save is gated on a non-empty name anyway).
  String _consentName() {
    final typed = _name.text.trim();
    return typed.isNotEmpty ? typed : context.l10n.familyConsentChildWord;
  }

  Widget _fold({
    required String id,
    required String title,
    required String summary,
    required List<Widget> children,
    bool forceOpen = false,
  }) {
    return FormFoldSection(
      title: title,
      summary: summary,
      expanded: forceOpen || _opened.contains(id),
      onToggle: () => setState(() {
        if (!_opened.remove(id)) _opened.add(id);
      }),
      children: children,
    );
  }

  Widget _guardianConsentSection(BuildContext context) {
    final l10n = context.l10n;
    return _fold(
      id: 'guardian',
      title: l10n.familyConsentSectionTitle,
      summary: l10n.familyConsentRequiredBadge,
      forceOpen: !_guardianConsent,
      children: [
        FormCheckRow(
          label: l10n.familyGuardianConsentText(
            _consentName(),
          ),
          value: _guardianConsent,
          onChanged: (v) => setState(() {
            _guardianConsent = v;
            _opened.add('guardian');
          }),
        ),
      ],
    );
  }

  Widget _allergenSection(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final showWithdraw = _isEdit && (_existing?.hasAllergenConsent ?? false);
    return _fold(
      id: 'allergens',
      title: l10n.familyAllergenSectionTitle,
      // A stored consent that predates the shopping-list wording keeps the
      // section open, so the offer to renew it is seen.
      forceOpen: _storedConsentCanRenew,
      summary: l10n.familyFoldedSummary(
        l10n.familyOptionalBadge,
        _allergens.length + _diets.length,
      ),
      children: [
        Text(
          l10n.familyAllergenHealthNote,
          style: AppTextStyles.captionText.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppDimensions.space8),
        FormCheckRow(
          // The wording the stored consent was given under, while it stands;
          // a new consent is given to the text that names the shopping list.
          label: _offersRenewal
              ? l10n.familyAllergenConsentText(
                  _consentName(),
                )
              : l10n.familyAllergenConsentTextV2(
                  _consentName(),
                ),
          value: _allergenConsent,
          onChanged: (v) => setState(() {
            _allergenConsent = v;
            if (!v) {
              _allergens = {};
              _diets = {};
            }
          }),
        ),
        if (_offersRenewal)
          FormCheckRow(
            label: l10n.familyAllergenConsentRenewText(
              _consentName(),
            ),
            value: _allergenConsentRenewed,
            onChanged: (v) => setState(() => _allergenConsentRenewed = v),
          ),
        if (_allergenConsent) ...[
          _choiceCard(
            l10n.allergenSectionAllergens,
            AllergenPreferenceOptions.allergens,
            _allergens,
          ),
          _choiceCard(
            l10n.allergenSectionDietary,
            AllergenPreferenceOptions.dietary,
            _diets,
          ),
          const SizedBox(height: AppDimensions.space8),
        ],
        // Withdraw sits inside the section so it's clearly the control that
        // erases the allergens and diets shown above (consent-clarity).
        if (showWithdraw)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ButleryTextButton(
              onPressed: _withdraw,
              label: l10n.familyWithdrawAllergenConsent,
              tone: ButleryTextButtonTone.danger,
            ),
          ),
      ],
    );
  }

  Widget _choiceCard(
    String title,
    Map<String, String> options,
    Set<String> chosen,
  ) => ButleryListSection(
    title: title,
    rows: [
      ButleryCheckboxGrid(
        options: options,
        isSelected: chosen.contains,
        onToggle: (key) => setState(
          () => chosen.contains(key) ? chosen.remove(key) : chosen.add(key),
        ),
      ),
    ],
  );

  /// Disliked-ingredients picker. A soft preference with no consent friction —
  /// always shown, no checkbox gate (unlike the allergen section).
  Widget _dislikesSection(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return _fold(
      id: 'dislikes',
      title: l10n.familyDislikesSectionTitle,
      summary: l10n.familyFoldedSummary(
        l10n.familyOptionalBadge,
        _dislikes.length,
      ),
      children: [
        Text(
          l10n.familyDislikesNote,
          style: AppTextStyles.captionText.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppDimensions.space8),
        Wrap(
          spacing: AppDimensions.space8,
          runSpacing: AppDimensions.space8,
          children: [
            for (final entry in _dislikeOptions.entries)
              FormChoice(
                label: entry.value,
                selected: _dislikes.contains(entry.key),
                onSelected: (on) => setState(() {
                  if (on) {
                    _dislikes.add(entry.key);
                  } else {
                    _dislikes.remove(entry.key);
                  }
                }),
              ),
          ],
        ),
      ],
    );
  }

  Widget _consentGivenInfo(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final consent = _existing!.guardianConsent!;
    final d = consent.at;
    final date =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(AppDimensions.space8),
          color: context.modeColors.heroPaleGreen,
          child: Row(
            children: [
              ButleryIcon(
                ButleryIcons.shieldCheck,
                size: AppDimensions.iconSize18,
                color: cs.onSurface,
              ),
              const SizedBox(width: AppDimensions.space8),
              Expanded(
                child: Text(
                  '${l10n.familyConsentGivenPrefix} $date · ${consent.consentVersion}',
                  style: AppTextStyles.captionText.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorBox(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppDimensions.space8),
    child: Text(
      (_vm.error).orEmpty(),
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.error,
      ),
    ),
  );
}
