import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wishes_coming_along_line.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';
import 'package:butlery/widgets/menu/party/party_ask_card.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/widgets/menu/menu_content_widgets.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_row.dart';
import 'package:butlery/widgets/menu/veckomeny_cloche_reveal.dart';
import 'package:butlery/widgets/menu/veckomeny_generating_week.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_composer.dart';
import 'package:butlery/widgets/menu/week_trip_tabs.dart';
import 'package:butlery/widgets/realtime/conflict_banner.dart';
import 'package:butlery/widgets/voice/voice_prompt_button.dart';
import 'package:butlery/widgets/menu/veckomeny_wish_top.dart';
import 'package:butlery/viewmodels/menu_wishes_viewmodel.dart';
import 'package:butlery/widgets/menu/veckomeny_quick_picks.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/social/family_presence_bar.dart';

/// The week menu's page body: the planning panel on top and the calendar,
/// suggestion or progress below it.
class VeckomenyBody extends StatelessWidget {
  const VeckomenyBody({
    super.key,
    required this.viewModel,
    required this.viewMode,
    required this.realtimeMenuId,
    required this.promptController,
    required this.promptFocusNode,
    required this.revealing,
    required this.draftCard,
    required this.onSetViewMode,
    required this.onGenerate,
    required this.onCancelPlanning,
    required this.onPromptChanged,
    required this.onRevealDone,
    required this.onPickWish,
    this.wishes,
    this.onOpenAllWishes,
    required this.onOpenSavedWeeks,
    required this.weekState,
    required this.onReplan,
    this.openDinners,
    this.activeWishSourceId,
    this.wishTopKey,
    this.weekKey,
    this.wishOpen = false,
    this.onWishClose,
    this.weekEditKey,
    this.onReplanInstead,
    this.readAs,
  });

  final MenuViewModel viewModel;
  final VeckomenyViewMode viewMode;
  final String? realtimeMenuId;
  final TextEditingController promptController;
  final FocusNode promptFocusNode;
  final bool revealing;
  final Widget? draftCard;
  final Future<void> Function(VeckomenyViewMode mode) onSetViewMode;
  final Future<void> Function({bool? pantryFocus}) onGenerate;
  final VoidCallback onCancelPlanning;
  final VoidCallback onPromptChanged;
  final VoidCallback onRevealDone;
  final ValueChanged<MenuWishFill> onPickWish;

  /// The saved wishes and last week's wish; without it only the built-ins
  /// show.
  final MenuWishesViewModel? wishes;
  final VoidCallback? onOpenAllWishes;
  final VoidCallback onOpenSavedWeeks;

  /// The week on screen: decides whether the ready-made wishes and "Börja
  /// planera om" are offered.
  final WeekFillState weekState;
  final VoidCallback onReplan;

  /// The middagar still open in the week on screen; null when not known.
  final int? openDinners;

  /// The wish chip whose fill is still in the prompt field.
  final String? activeWishSourceId;

  /// The wish field opened into its box (Meny A): the ready-made wishes move
  /// into it, the week below is dimmed and the main button stands under it.
  /// Keeps the field's state (and focus) when the box opens and the field
  /// moves in the tree.
  final GlobalKey? wishTopKey;
  final GlobalKey? weekKey;
  final bool wishOpen;
  final VoidCallback? onWishClose;

  /// The change card under the wish field's text (V-136), and what its
  /// "plan again instead" button runs.
  final GlobalKey<WeekEditComposerState>? weekEditKey;
  final VoidCallback? onReplanInstead;

  /// What a misspelled wish was read as, under the shut field.
  final Widget? readAs;

  static const double _minContentHeight = 150;

  bool get _showsWishes =>
      !viewModel.hasMenu &&
      !viewModel.isGenerating &&
      (weekState == WeekFillState.empty || weekState == WeekFillState.partial);

  Widget? _wishChips() {
    if (!_showsWishes) return null;
    // Shown with text in the field too, so the chip that made the fill stays
    // visible as selected.
    if (wishes case final wishes?) {
      return ListenableBuilder(
        listenable: wishes,
        builder: (context, _) => VeckomenyQuickPicks(
          activeSourceId: activeWishSourceId,
          onPick: onPickWish,
          lastWish: wishes.lastWish,
          savedWishes: wishes.wishes,
          onOpenAll: onOpenAllWishes,
          dinnerDays: wishes.dinnerDays,
          dinnerCount: openDinners,
        ),
      );
    }
    return VeckomenyQuickPicks(
      activeSourceId: activeWishSourceId,
      onPick: onPickWish,
      dinnerCount: openDinners,
    );
  }

  Widget _wishTop(BuildContext context) => VeckomenyWishTop(
    key: wishTopKey,
    open: wishOpen,
    controller: promptController,
    focusNode: promptFocusNode,
    isGenerating: viewModel.isGenerating,
    chips: _wishChips(),
    onClear: () {
      promptController.clear();
      onPromptChanged();
    },
    onChanged: onPromptChanged,
    // Voice prompt (kb-whisper plan): transcript lands EDITABLE here, the
    // user reviews before generating.
    voiceButton: VoicePromptButton(
      enabled: !viewModel.isGenerating,
      onTranscript: (text) {
        promptController.text = text;
        promptController.selection = TextSelection.collapsed(
          offset: text.length,
        );
        promptFocusNode.requestFocus();
        onPromptChanged();
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    // The wish box plans the week, which a teen cannot.
    final teen = context.watch<HouseholdWeekViewModel?>()?.isTeen ?? false;
    final top = realtimeMenuId == null && !teen ? _wishTop(context) : null;
    if (top == null) return _week(context);
    if (!wishOpen) {
      return Column(
        children: [
          SingleChildScrollView(
            primary: false,
            child: Column(children: [top, ?readAs]),
          ),
          Expanded(child: _week(context)),
        ],
      );
    }
    // Opened, the box lies over the week with the scrim under it, and the
    // button strip is laid out first, so the box scrolls inside the room that
    // is left whatever the text size.
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (_, region) => Stack(
              children: [
                Positioned.fill(child: _week(context)),
                if (onWishClose != null)
                  Positioned.fill(
                    child: VeckomenyWishScrim(onClose: onWishClose!),
                  ),
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: region.maxHeight),
                    child: SingleChildScrollView(primary: false, child: top),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _week(BuildContext context) =>
      KeyedSubtree(key: weekKey, child: _weekContent(context));

  Widget _weekContent(BuildContext context) {
    // At large text on a short phone the top of the page took the whole
    // height and left the planning panel none (BUT-2341), so it scrolls
    // once it would leave the content under [_minContentHeight], and never
    // takes more than a third of a body shorter than that.
    final household = context.watch<HouseholdWeekViewModel?>();
    final teen = household?.isTeen ?? false;
    // A household week stands where the person's own was, so an adult keeps
    // the way to their own weeks once it has dishes too.
    final householdAdult = (household?.active ?? false) && !teen;
    final showsSavedWeeks =
        (_showsWishes && weekState == WeekFillState.empty) ||
        (householdAdult &&
            !viewModel.isGenerating &&
            (weekState == WeekFillState.partial ||
                weekState == WeekFillState.full));
    return LayoutBuilder(
      builder: (_, constraints) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(
                constraints.maxHeight / 3,
                constraints.maxHeight - _minContentHeight,
              ),
            ),
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                children: [
                  LayoutComponents.offlineIndicator(),
                  // BUT-407: online-members presence bar (union across groups).
                  const FamilyPresenceBar(),
                  // BUT-408: live cooking session card for the user's groups.
                  const VeckomenyCookingSessionCard(),
                  ?draftCard,
                  const HouseholdWeekLine(),
                  if (realtimeMenuId == null) const WeekTripTabs(),
                  // Only on the week "Föreslå veckomeny" placed wishes in, never
                  // in the empty week when it opens.
                  if (realtimeMenuId == null)
                    Builder(
                      builder: (context) {
                        final vm = context.watch<WeeklyMenuPlanViewModel>();
                        return DishWishesComingAlongLine(
                          count: vm.dishWishesPlaced,
                          waiting: vm.dishWishesWaiting,
                          unsuited: vm.dishWishesUnsuited,
                          unchecked: vm.dishWishesUnchecked,
                          weekIsEmpty: weekState == WeekFillState.empty,
                        );
                      },
                    ),
                  if (realtimeMenuId == null) const PartyAskCard(),
                  // A new generation would overwrite the menu for everyone;
                  // an account that cannot edit the household week plans
                  // nothing.
                  if (realtimeMenuId == null)
                    Padding(
                      padding:
                          AppDimensions.responsiveContentPadding(
                            context,
                          ).copyWith(
                            top: VeckomenyViewModeToggle.tabReach,
                            bottom: VeckomenyViewModeToggle.tabReach,
                          ),
                      // Straight under the padding: a box between them would
                      // cut the reach off at its own edge.
                      child: ButleryExpandedHitArea(
                        reach: const EdgeInsets.symmetric(
                          vertical: VeckomenyViewModeToggle.tabReach,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppDimensions.space12,
                          children: [
                            VeckomenyViewModeToggle(
                              mode: viewMode,
                              onSelect: (mode) =>
                                  unawaited(onSetViewMode(mode)),
                            ),
                            if (showsSavedWeeks)
                              ButleryListRow(
                                label: context.l10n.menuSavedWeeksRow,
                                subtitle: householdAdult
                                    ? context.l10n.menuSavedWeeksOwnKept
                                    : null,
                                leading: ButleryIcons.folder,
                                onTap: onOpenSavedWeeks,
                              ),
                            if (_showsWishes &&
                                weekState == WeekFillState.empty)
                              Builder(
                                builder: (context) => UsualWeekRow(
                                  weekStart: context
                                      .watch<WeeklyMenuPlanViewModel>()
                                      .currentWeekStart,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (realtimeMenuId case final id?)
                    ConflictBanner(filterDocId: id),
                ],
              ),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: AppDimensions.responsiveHorizontalPadding(context),
                    child: viewModel.isGenerating
                        ? SingleChildScrollView(
                            child: VeckomenyGeneratingWeek(
                              onCancel: onCancelPlanning,
                            ),
                          )
                        : realtimeMenuId == null &&
                              (viewMode == VeckomenyViewMode.kalender ||
                                  !(viewModel.hasMenu ||
                                      viewModel.hasError ||
                                      viewModel.noMatchOutcome != null))
                        ? SingleChildScrollView(
                            // BUT-1611: per-meal "who's home" lives inside the
                            // calendar (faces on each slot + a collapsible
                            // week overview), not a separate strip.
                            child: Column(
                              children: [
                                WeekEditComposer(
                                  key: weekEditKey,
                                  controller: promptController,
                                  asList: viewMode == VeckomenyViewMode.lista,
                                  liveMenu: realtimeMenuId != null,
                                  hidden: wishOpen,
                                  replanLabel:
                                      weekState == WeekFillState.partial
                                      ? context.l10n.weekEditFillRestInstead
                                      : null,
                                  onReplan: onReplanInstead,
                                ),
                                CalendarWeeklyMenuWidget(
                                  onRefinePrompt: promptFocusNode.requestFocus,
                                  asList: viewMode == VeckomenyViewMode.lista,
                                ),
                                // A new plan would rewrite the week for
                                // everyone; a teen cannot edit it.
                                if (!teen &&
                                    (weekState == WeekFillState.partial ||
                                        weekState == WeekFillState.full) &&
                                    !context
                                        .watch<WeeklyMenuPlanViewModel>()
                                        .selectionMode)
                                  Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: VeckomenyConnectivity(
                                      builder: (context, isOnline) =>
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minHeight:
                                                  AppDimensions.minTouchTarget,
                                            ),
                                            child: ActionButtons.textButton(
                                              context,
                                              key: const ValueKey(
                                                'veckomeny-replan',
                                              ),
                                              label:
                                                  context.l10n.menuReplanButton,
                                              onPressed: isOnline
                                                  ? onReplan
                                                  : null,
                                            ),
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : Column(
                            children: [
                              // P5-U25: fewer dishes than asked is a partial
                              // outcome, named above the list.
                              if (viewModel.partialOutcome != null &&
                                  !viewModel.hasError)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppDimensions.space8,
                                  ),
                                  child: VeckomenyPartialResult(
                                    outcome: viewModel.partialOutcome!,
                                  ),
                                ),
                              Expanded(
                                child:
                                    viewModel.noMatchOutcome != null &&
                                        !viewModel.hasError
                                    // P6-U01: nothing matched is its own
                                    // outcome, never "Ett fel uppstod".
                                    ? VeckomenyNoMatch(
                                        outcome: viewModel.noMatchOutcome!,
                                        onEditPrompt:
                                            promptFocusNode.requestFocus,
                                        onPlanYourself: () => unawaited(
                                          onSetViewMode(
                                            VeckomenyViewMode.kalender,
                                          ),
                                        ),
                                      )
                                    : MenuContentWidgets.buildMenuContent(
                                        context,
                                        viewModel: viewModel,
                                        votingViewModel:
                                            viewModel.votingViewModel,
                                        onRetry:
                                            promptController.text.isNotEmpty
                                            ? () => unawaited(
                                                onGenerate(
                                                  pantryFocus: viewModel
                                                      .pantryFocusFor(
                                                        promptController.text,
                                                      ),
                                                ),
                                              )
                                            : null,
                                      ),
                              ),
                            ],
                          ),
                  ),
                ),
                if (revealing)
                  Positioned.fill(
                    child: VeckomenyClocheReveal(
                      onDone: onRevealDone,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
