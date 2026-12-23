import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/distinct_initials.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/who_is_eating_viewmodel.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';

/// Outcome of the who's-eating picker.
///
/// [skipped] = "hoppa över": log the cook with no attendance. Otherwise
/// [attendeeMemberIds] holds the selected members.
class WhoAteResult {
  final bool skipped;
  final List<String> attendeeMemberIds;

  const WhoAteResult.attended(this.attendeeMemberIds) : skipped = false;
  const WhoAteResult.skipped() : skipped = true, attendeeMemberIds = const [];
}

class _PickerConfig {
  final String title;
  final String subtitle;
  final String Function(int count) confirmLabel;
  final String skipLabel;

  const _PickerConfig({
    required this.title,
    required this.subtitle,
    required this.confirmLabel,
    required this.skipLabel,
  });
}

/// Present the "vem åt?" picker on a "lagat idag" tap.
///
/// Loads the roster first because the solo-account case (roster ≤ 1) skips the
/// sheet entirely — the feature stays invisible until a household has family
/// members. Returns `null` when the sheet is dismissed (no cook logged), a
/// [WhoAteResult.skipped] for "hoppa över", or [WhoAteResult.attended] with the
/// selected members on "klar".
Future<WhoAteResult?> showWhoIsEatingSheet(
  BuildContext context, {
  required String recipeTitle,
}) {
  final l10n = context.l10n;
  return _showRosterPicker(
    context,
    config: _PickerConfig(
      title: l10n.whoAteTitle,
      subtitle: recipeTitle,
      confirmLabel: l10n.whoAteConfirm,
      skipLabel: l10n.whoAteSkip,
    ),
  );
}

Future<WhoAteResult?> _showRosterPicker(
  BuildContext context, {
  required _PickerConfig config,
}) async {
  final vm = WhoIsEatingViewModel();
  await vm.load(allowCreateHousehold: true);
  if (!context.mounted) {
    vm.dispose();
    return null;
  }

  // A roster-load blip must not be mistaken for "no family": both recover by
  // making no change, but keep the reasons distinct so a transient failure on a
  // real household reads as a degraded load, not a solo account.
  if (vm.hasError) {
    vm.dispose();
    return const WhoAteResult.skipped();
  }

  // Solo account (just the owner) → no picker, exactly as before the feature
  // existed. It stays invisible until family is added.
  if (vm.roster.length <= 1) {
    vm.dispose();
    return const WhoAteResult.skipped();
  }

  final result = await showButlerySheet<WhoAteResult>(
    context: context,
    builder: (_) => ChangeNotifierProvider<WhoIsEatingViewModel>.value(
      value: vm,
      child: _WhoIsEatingSheet(config: config),
    ),
  );
  vm.dispose();
  return result;
}

class _WhoIsEatingSheet extends StatelessWidget {
  final _PickerConfig config;

  const _WhoIsEatingSheet({required this.config});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<WhoIsEatingViewModel>();
    final cs = Theme.of(context).colorScheme;
    final canConfirm = vm.selectedCount > 0;
    // Over the whole roster, so two members with the same initials do not
    // share an avatar.
    final initials = distinctInitials([
      for (final m in vm.roster) m.displayName,
    ]);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space24,
          AppDimensions.space12,
          AppDimensions.space24,
          AppDimensions.space24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              config.title,
              style: AppTextStyles.headlineSmall.copyWith(color: cs.onSurface),
            ),
            const SizedBox(height: AppDimensions.space4),
            Text(
              config.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.labelMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppDimensions.space12),
            Flexible(
              child: ButlerySheetListCard(
                child: ListView.separated(
                  shrinkWrap: true,
                  // On a phone the app-wide "!" feedback button floats over
                  // this list at the same right edge, so without this inset it
                  // covers a row's checkbox (BUT-2261). The buttons below sit
                  // lower than it and keep the full width.
                  padding: const EdgeInsetsDirectional.only(
                    end: AppDimensions.minTouchTarget + AppDimensions.space8,
                  ),
                  itemCount: vm.roster.length,
                  separatorBuilder: (_, _) => const ButleryDivider(spacing: 1),
                  itemBuilder: (_, i) {
                    final member = vm.roster[i];
                    final selected = vm.isSelected(member.memberId);
                    return DinerToggleRow(
                      member: member,
                      initials: initials[i],
                      selected: selected,
                      onTap: () => vm.toggle(member.memberId),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: AppDimensions.space16),
            ActionButtons.primaryButton(
              context,
              onPressed: canConfirm
                  ? () => Navigator.pop(
                      context,
                      WhoAteResult.attended(vm.selectedMemberIds),
                    )
                  : null,
              icon: ButleryIcons.circleCheck,
              label: config.confirmLabel(vm.selectedCount),
              isExpanded: true,
            ),
            const SizedBox(height: AppDimensions.space8),
            ButleryTextButton(
              expanded: true,
              tone: ButleryTextButtonTone.muted,
              onPressed: () =>
                  Navigator.pop(context, const WhoAteResult.skipped()),
              label: config.skipLabel,
            ),
          ],
        ),
      ),
    );
  }
}

/// One toggleable roster member row inside the picker: a hairline row, the
/// face, the name with the age band, and a checkbox.
class DinerToggleRow extends StatelessWidget {
  final HouseholdRosterMember member;
  final String initials;
  final bool selected;
  final VoidCallback onTap;

  const DinerToggleRow({
    super.key,
    required this.member,
    required this.initials,
    required this.selected,
    required this.onTap,
  });

  String _tag(BuildContext context) {
    final l10n = context.l10n;
    // Accounts have no age band — they read as adults; diner profiles use their
    // coarse age band label.
    if (member.type == HouseholdMemberType.user || member.ageBand == null) {
      return l10n.ageBandAdult;
    }
    return ageBandLabel(l10n, member.ageBand!);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      toggled: selected,
      label: context.l10n.a11yToggleDiner,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.sheetRowMinHeight,
              ),
              child: Row(
                children: [
                  FamilyAvatar(
                    name: member.displayName,
                    initials: initials,
                    color: parseAvatarColor(context, member.avatarColor),
                    size: AppDimensions.familyAvatarCompactSize,
                    round: true,
                  ),
                  const SizedBox(width: AppDimensions.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          member.displayName,
                          style: AppTextStyles.labelLargeBold.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                        Text(
                          _tag(context),
                          style: AppTextStyles.captionBold.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ExcludeSemantics(
                    child: IgnorePointer(
                      child: ButleryCheckbox(
                        value: selected,
                        onChanged: (_) {},
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
