import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/core/utils/distinct_initials.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/family_rating_entry_viewmodel.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/star_rating_row.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// Open the "vad tyckte ni?" family rating-entry screen. Auto-chained after the
/// who's-eating pick (pass the diners who ate as [presentMemberIds]) and from
/// the manual "Betygsätt som familj" button (pass null → whole roster).
Future<void> showFamilyRatingEntry(
  BuildContext context, {
  required String recipeId,
  required String recipeTitle,
  List<String>? presentMemberIds,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => FamilyRatingEntryView(
        recipeId: recipeId,
        recipeTitle: recipeTitle,
        presentMemberIds: presentMemberIds,
      ),
    ),
  );
}

class FamilyRatingEntryView extends StatefulWidget {
  final String recipeId;
  final String recipeTitle;
  final List<String>? presentMemberIds;

  const FamilyRatingEntryView({
    super.key,
    required this.recipeId,
    required this.recipeTitle,
    this.presentMemberIds,
  });

  @override
  State<FamilyRatingEntryView> createState() => _FamilyRatingEntryViewState();
}

class _FamilyRatingEntryViewState extends State<FamilyRatingEntryView> {
  late final FamilyRatingEntryViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = FamilyRatingEntryViewModel(
      recipeId: widget.recipeId,
      presentMemberIds: widget.presentMemberIds,
    )..load();
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<FamilyRatingEntryViewModel>.value(
      value: _vm,
      child: _FamilyRatingEntryContent(recipeTitle: widget.recipeTitle),
    );
  }
}

class _FamilyRatingEntryContent extends StatelessWidget {
  final String recipeTitle;

  const _FamilyRatingEntryContent({required this.recipeTitle});

  Future<void> _save(BuildContext context) async {
    if (!context.mounted) return;
    final vm = context.read<FamilyRatingEntryViewModel>();
    final ok = await vm.save();
    if (!context.mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      SnackBarUtils.showErrorWithRetry(
        context,
        vm.error ?? context.l10n.familyRatingSaveFailed,
        onRetry: () => _save(context),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final vm = context.watch<FamilyRatingEntryViewModel>();

    // The recipe is the line under the title, in the bar's own foreground: the
    // old saffron text on ink was not readable (tokens.json text roles;
    // saffron is never text on ink).
    final initialLoad = vm.isLoading && vm.present.isEmpty;
    return PopScope(
      canPop: !vm.hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard =
            await CommonDialogActions.showUnsavedChangesConfirmation(
              context: context,
            );
        if (discard == true && context.mounted) Navigator.of(context).pop();
      },
      child: ButleryPage.undersida(
        title: l10n.familyRatingTitle,
        secondaryLine: recipeTitle,
        secondaryLineIsLive: false,
        // Only the INITIAL load replaces the form with a spinner; during save()
        // the form + (disabled) actions stay put so the screen doesn't flicker.
        // The actions take the tab bar's place, and nothing stands there while
        // the spinner shows.
        body: initialLoad
            ? StateWidget.loading(message: l10n.loadingFamily)
            : _body(context, vm, l10n),
        bottomNavigationBar: initialLoad
            ? const SizedBox.shrink()
            : _actions(context, vm, l10n),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    FamilyRatingEntryViewModel vm,
    AppLocalizations l10n,
  ) {
    // Holder name powers the "inmatat av {name}" attribution on proxy rows.
    String? holderName;
    for (final m in vm.present) {
      if (vm.isHolder(m.memberId)) {
        holderName = m.displayName;
        break;
      }
    }

    final initials = distinctInitials([
      for (final m in vm.present) m.displayName,
    ]);

    return ListView(
      padding: AppDimensions.paddingAll16,
      children: [
        ButleryRowGroup(
          onCard: true,
          rows: [
            for (var i = 0; i < vm.present.length; i++)
              _DinerRatingRow(
                member: vm.present[i],
                initials: initials[i],
                stars: vm.starsFor(vm.present[i].memberId),
                isHolder: vm.isHolder(vm.present[i].memberId),
                holderName: holderName,
                onChanged: (s) => vm.setStars(vm.present[i].memberId, s),
              ),
          ],
        ),
        const SizedBox(height: AppDimensions.space16),
        _privateNote(context, l10n),
      ],
    );
  }

  Widget _privateNote(BuildContext context, AppLocalizations l10n) {
    return Text(
      '${l10n.familyRatingNoteSkip} ${l10n.familyRatingNoteCounts}'
      '${l10n.familyRatingNoteAnonymous}',
      style: AppTextStyles.bodyMedium.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    FamilyRatingEntryViewModel vm,
    AppLocalizations l10n,
  ) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          AppDimensions.space8,
          AppDimensions.space16,
          AppDimensions.space16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ActionButtons.primaryButton(
              context,
              onPressed: (vm.hasAnyRating && !vm.isLoading)
                  ? () => _save(context)
                  : null,
              icon: ButleryIcons.check,
              label: l10n.familyRatingSave,
              isExpanded: true,
            ),
            const SizedBox(height: AppDimensions.space8),
            SizedBox(
              width: double.infinity,
              child: ButleryTextButton(
                onPressed: () => Navigator.of(context).pop(),
                label: l10n.whoAteSkip,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One diner: avatar, name and the five stars on one line. The stars drop
/// under the name only when the name's widest word does not fit beside them.
class _DinerRatingRow extends StatelessWidget {
  final HouseholdRosterMember member;
  final int stars;
  final bool isHolder;
  final String? holderName;
  final String initials;
  final ValueChanged<int> onChanged;

  const _DinerRatingRow({
    required this.member,
    required this.initials,
    required this.stars,
    required this.isHolder,
    required this.holderName,
    required this.onChanged,
  });

  /// A proxy row is another *account holder* entered on this device — flag that
  /// it won't overwrite their own private rating. Diner profiles never mirror,
  /// so they need no such note.
  bool get _isProxyUser => member.type == HouseholdMemberType.user && !isHolder;

  static const double _starWidth = AppDimensions.space32;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final you = isHolder ? ' · ${l10n.familyRatingYou}' : '';
    final fullName = '${member.displayName}$you';
    final nameStyle = AppTextStyles.bodyLarge.copyWith(color: cs.onSurface);
    final name = Text.rich(
      TextSpan(
        text: member.displayName,
        children: [
          if (isHolder)
            TextSpan(
              text: you,
              style: AppTextStyles.bodyMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
        ],
      ),
      style: nameStyle,
      semanticsLabel: stars == 0
          ? '$fullName, ${l10n.familyRatingNotSet}'
          : null,
    );
    final face = FamilyAvatar(
      name: member.displayName,
      color: parseAvatarColor(context, member.avatarColor),
      initials: initials,
      size: AppDimensions.ratingEntryAvatarSize,
      round: true,
    );
    Widget starRow(double width) => StarRatingRow(
      rating: stars.toDouble(),
      size: AppDimensions.iconSizeL,
      slot: width,
      slotHeight: AppDimensions.minTouchTarget,
      onRatingChanged: (v) => onChanged(v.toInt()),
      semanticsLabel: (s) => l10n.a11yRateStarsForMember(member.displayName, s),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              const starsWidth = 5 * _starWidth;
              const faceWidth = AppDimensions.ratingEntryAvatarSize;
              final beside =
                  box.maxWidth - starsWidth - faceWidth - AppDimensions.space12;
              final fits = widestWord(context, [fullName], nameStyle) <= beside;
              final top = Row(
                children: [
                  face,
                  const SizedBox(width: AppDimensions.space12),
                  Expanded(child: name),
                  if (fits) starRow(_starWidth),
                ],
              );
              if (fits) return top;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  top,
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: starRow(AppDimensions.minTouchTarget),
                    ),
                  ),
                ],
              );
            },
          ),
          if (_isProxyUser && holderName != null) ...[
            const SizedBox(height: AppDimensions.space4),
            Text(
              l10n.familyRatingProxyNote(holderName!),
              style: AppTextStyles.captionText.copyWith(
                color: cs.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
