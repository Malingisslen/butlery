// lib/views/cooking_mode_view.dart

import 'package:butlery/widgets/common/surfaces/butlery_ink_box.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/swap_notes.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe/ingredient_swap_action.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:butlery/core/utils/haptics.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:butlery/widgets/common/butlery_focus_ring.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/os_permission_helper.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe/ingredient_display_row.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/services/notifications/local_timer_notification_service.dart';
import 'package:butlery/services/notifications/notification_permission_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/utils/duration_parser.dart';
import 'package:butlery/viewmodels/cooking/cooking_voice_controller.dart';
import 'package:butlery/viewmodels/cooking_mode_viewmodel.dart';
import 'package:butlery/views/cooking_mode/cooking_step_card.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/views/cooking_mode/ingredient_quantity_split.dart';
import 'package:butlery/views/cooking_mode/cooking_guest_needs.dart';
import 'package:butlery/views/cooking_mode/cooking_portion_apart.dart';
import 'package:butlery/viewmodels/cooking/portion_lines.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/tappable_wrapper.dart';
import 'package:butlery/widgets/cooking/active_timers_strip.dart';
import 'package:butlery/widgets/cooking/step_countdown_line.dart';
import 'package:butlery/widgets/recipe/recipe_step_timer.dart';
import 'package:butlery/widgets/cooking/step_timer_widget.dart';
import 'package:butlery/widgets/cooking/cooking_base.dart';
import 'package:butlery/widgets/cooking/voice_assist_button.dart';
import 'package:butlery/widgets/cooking/voice_heard_chip.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/widgets/cooking/substitution_bottom_sheet.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';

/// How cooking mode was left without cooking, returned to the view that
/// pushed it. "Klart" on the last step returns the [CookedAmount] instead.
///
/// - [editRecipe]: "Skriv stegen" from a recipe without steps.
/// - [saveCopy]: "Spara min kopia" from someone else's recipe without steps
///   (Q6-05 = C): the user's own copy, never an edit of theirs.
/// - [toShoppingList]: "Till inköpslistan" from a recipe without steps
enum CookingModeExit { editRecipe, saveCopy, toShoppingList }

/// The device effects a cooking session has. Injectable so the session
/// rules can be proven without platform channels.
abstract class CookingSessionEffects {
  void lockLandscape();
  void lockPortrait();
  void releaseOrientation();
  void keepScreenAwake({required bool on});
  void edgeToEdge();
}

/// Production effects: SystemChrome and the wakelock.
class DefaultCookingSessionEffects implements CookingSessionEffects {
  const DefaultCookingSessionEffects();

  @override
  void lockLandscape() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void lockPortrait() {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  @override
  void releaseOrientation() {
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  @override
  void keepScreenAwake({required bool on}) {
    if (on) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
  }

  @override
  void edgeToEdge() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
}

/// Rotation is forced only under 768 px on the shortest side; above that the
/// view follows the device.
const double cookingLandscapeLockBelow = 768;

/// True when a screen of [size] gets forced landscape in cooking mode.
bool cookingForcesLandscape(Size size) =>
    size.shortestSide < cookingLandscapeLockBelow;

/// The start and end of a cooking session, kept apart from the widget so the
/// rules are testable.
///
/// A recipe without steps is not a session: no forced rotation, no kept-awake
/// screen and no "lagar just nu" signal. The screen
/// is kept awake only while the view lives.
class CookingSessionLifecycle {
  CookingSessionLifecycle({required this.vm, required this.effects});

  final CookingModeViewModel vm;
  final CookingSessionEffects effects;

  bool _started = false;
  bool _active = false;
  bool _lockedOrientation = false;
  bool _portrait = false;

  /// Whether rotation is forced for this session, so the cook can flip it.
  bool get canRotate => _lockedOrientation;

  /// Flips between the forced landscape and an upright phone.
  void toggleOrientation() {
    if (!_lockedOrientation) return;
    _portrait = !_portrait;
    if (_portrait) {
      effects.lockPortrait();
    } else {
      effects.lockLandscape();
    }
  }

  /// Starts the session once, for a screen of [screen] size.
  void start(Size screen) {
    if (_started) return;
    _started = true;
    if (!vm.hasSteps) return;
    _active = true;
    if (cookingForcesLandscape(screen)) {
      effects.lockLandscape();
      _lockedOrientation = true;
    }
    effects.keepScreenAwake(on: true);
    effects.edgeToEdge();
    // BUT-408: broadcast "lagar just nu" to friend groups. Fire-and-forget
    // — the VM swallows errors so a failed broadcast never blocks the cook.
    vm.onEnter();
  }

  /// Ends the session and gives the device back.
  void end() {
    if (!_active) return;
    _active = false;
    // BUT-408: clear the broadcast. onExit() reads no VM state that dispose
    // clears, so the ordering is about signalling intent.
    vm.onExit();
    if (_lockedOrientation) effects.releaseOrientation();
    effects.keepScreenAwake(on: false);
    effects.edgeToEdge();
  }
}

Future<void> _showTextSizeMenu(
  BuildContext buttonContext,
  CookingModeViewModel vm,
) async {
  final l10n = buttonContext.l10n;
  final labels = [
    l10n.cookingTextSizeSmall,
    l10n.cookingTextSizeMedium,
    l10n.cookingTextSizeLarge,
  ];
  final picked = await showButleryMenuSheet<int>(
    buttonContext,
    semanticLabel: l10n.a11yCookingModeFontScale,
    choices: [
      for (var i = 0; i < labels.length; i++)
        ButleryMenuChoice<int>(
          value: i,
          label: labels[i],
          selected: CookingModeViewModel.fontScaleOptions[i] == vm.fontScale,
          trailingIcon: CookingModeViewModel.fontScaleOptions[i] == vm.fontScale
              ? ButleryIcons.check
              : null,
        ),
    ],
  );
  if (picked != null) vm.setFontScaleIndex(picked);
}

/// Full-screen cooking mode.
/// Keeps the screen awake while it lives, and forces landscape on screens
/// under 768 px.
class CookingModeView extends StatefulWidget {
  final Recipe recipe;

  /// The choices and swaps of the week's dish being cooked.
  final List<EntryVariant> weekVariants;

  /// What the guests need when the dish is cooked for a party (BUT-2546).
  final GuestNeeds? guestNeeds;

  /// Optional override for the household's tracked allergens (tests); null
  /// reads the signed-in profile and cached household sources.
  final UserAllergenPreferences? householdAllergens;

  /// BUT-1613: members home for this meal when launched from a planned
  /// weekly-menu slot — opens cooking mode pre-scaled to who's home. Null for
  /// every other entry point (→ household default).
  final int? presentServings;

  /// The portions the user picked by hand on the recipe page, ahead of
  /// [presentServings] and the household default.
  final int? chosenPortions;

  /// The amount chosen on the recipe page for a recipe without portions.
  final BatchSize batch;

  /// Device effects; production uses [DefaultCookingSessionEffects].
  final CookingSessionEffects effects;

  /// Q6-05 = C (produktbeslut 2026-09-27): the recipe is not the user's to
  /// edit, so the empty state offers "Spara min kopia" instead of "Skriv
  /// stegen". Decided by recipe detail, which knows who owns the recipe.
  final bool copyInsteadOfEdit;

  const CookingModeView({
    super.key,
    required this.recipe,
    this.weekVariants = const [],
    this.guestNeeds,
    this.householdAllergens,
    this.presentServings,
    this.chosenPortions,
    this.batch = BatchSize.one,
    this.copyInsteadOfEdit = false,
    this.effects = const DefaultCookingSessionEffects(),
  });

  @override
  State<CookingModeView> createState() => _CookingModeViewState();
}

class _CookingModeViewState extends State<CookingModeView> {
  // Hoisted out of build() so initState/dispose can wire the BUT-408
  // session broadcast lifecycle alongside wakelock/orientation setup.
  late final CookingModeViewModel _vm;
  late final CookingSessionLifecycle _lifecycle;

  // Köksbutlern: the voice layer's
  // state machine, scoped to this cooking session exactly like `_vm`. Null
  // for a recipe without steps, which is not a cooking session.
  CookingVoiceController? _voiceController;

  // The timer notice is shown once per session: a notice repeated at every
  // timer has not accepted the answer.
  bool _timerNoticeShown = false;

  StreamSubscription<List<StepTimerEntry>>? _timersSub;
  final Set<String> _announcedExpired = {};

  @override
  void initState() {
    super.initState();
    _vm = CookingModeViewModel(
      recipe: widget.recipe,
      weekVariants: widget.weekVariants,
      guestNeeds: widget.guestNeeds,
      householdAllergens: widget.householdAllergens,
      presentServings: widget.presentServings,
      chosenPortions: widget.chosenPortions,
      batch: widget.batch,
      initialStepIndex: CookingStepMemory.recall(widget.recipe.id),
    );
    _vm.addListener(_rememberStep);
    if (CookingStepMemory.recall(widget.recipe.id) == 0) {
      // A step remembered before the app was closed arrives a moment later.
      CookingStepMemory.load(widget.recipe.id).then((step) {
        if (mounted) _vm.restoreStep(step);
      });
    }
    _lifecycle = CookingSessionLifecycle(vm: _vm, effects: widget.effects);
    if (!_vm.hasSteps) return;

    _voiceController = CookingVoiceController(
      voiceCapture: ServiceLocator.get<VoiceCaptureService>(),
      tts: ServiceLocator.get<TtsService>(),
      timers: ServiceLocator.get<StepTimerService>(),
      cookingVm: _vm,
      substitutions: ServiceLocator.get<SubstitutionSuggestionService>(),
      beforeTimerStart: _warnBeforeTimer,
    );
    // TtsService.init() is idempotent-safe (re-probes Swedish-voice
    // availability); the controller notifies when it resolves, so the
    // app-bar toggle reveals through its own ListenableBuilder — a
    // setState here couldn't reach it past the const content subtree.
    _voiceController!.init();
    final timerService = ServiceLocator.get<StepTimerService>();
    // A timer that expired while cooking mode was closed was already heard.
    _announcedExpired.addAll([
      for (final e in timerService.currentTimers)
        if (e.isExpired && e.id.startsWith('step-')) e.id,
    ]);
    _timersSub = timerService.timers.listen(_onTimersChanged);
  }

  // Expiry is announced here, not in the sheet, so a timer started from the
  // chip is announced with no sheet open and a sheet-started one only once.
  void _onTimersChanged(List<StepTimerEntry> entries) {
    if (!mounted) return;
    final expiredNow = <String>{
      for (final e in entries)
        if (e.isExpired && e.id.startsWith('step-')) e.id,
    };
    // A reset or restarted timer is no longer expired and may announce again.
    _announcedExpired.retainAll(expiredNow);
    for (final id in expiredNow) {
      if (_announcedExpired.add(id)) _announceExpired();
    }
  }

  void _announceExpired() {
    AppHaptics.medium();
    CapturedSnackBars.capture(
      context,
    ).showConfirmation(context.l10n.timerExpired);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Needs the screen size, so it runs here rather than in initState; the
    // lifecycle starts only once.
    _lifecycle.start(MediaQuery.sizeOf(context));
  }

  /// The notice before a timer starts without notification permission
  /// (P6-U07 mechanism). Shared by the timer sheet
  /// and the voice command.
  Future<void> _warnBeforeTimer() async {
    if (_timerNoticeShown || !mounted) return;
    final service = ServiceLocator.tryGet<NotificationPermissionService>();
    if (service == null) return;
    final shown = await service.warnBeforeTimerIfNeeded(context);
    if (shown) {
      _timerNoticeShown = true;
      return;
    }
    if (!mounted) return;
    await ServiceLocator.tryGet<LocalTimerNotificationService>()
        ?.offerExactAlarmsOnce(context);
  }

  // Leaving by X or back keeps the step; Klart clears it before popping.
  void _rememberStep() =>
      CookingStepMemory.remember(widget.recipe.id, _vm.currentStepIndex);

  @override
  void dispose() {
    _timersSub?.cancel();
    _vm.removeListener(_rememberStep);
    _lifecycle.end();
    // The voice controller reads the VM during teardown of an in-flight
    // capture — dispose it before the VM it depends on.
    _voiceController?.dispose();
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A recipe with no steps would render a broken "Steg 1 av 0" cooking
    // UI — show the drawn empty state with a way on instead.
    final voiceController = _voiceController;
    if (!_vm.hasSteps || voiceController == null) {
      return ListenableBuilder(
        listenable: _vm,
        builder: (context, _) => CookingNoStepsState(
          swaps: _vm.allSwaps,
          guestVerdict: _vm.guestVerdict,
          householdVerdict: _vm.householdVerdict,
          hasIngredients: widget.recipe.ingredients.any(
            (line) => line.trim().isNotEmpty,
          ),
          copyInsteadOfEdit: widget.copyInsteadOfEdit,
          onWriteSteps: () => Navigator.of(context).pop(
            widget.copyInsteadOfEdit
                ? CookingModeExit.saveCopy
                : CookingModeExit.editRecipe,
          ),
          onToShoppingList: () =>
              Navigator.of(context).pop(CookingModeExit.toShoppingList),
          onClose: () => Navigator.of(context).pop(),
        ),
      );
    }
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<CookingModeViewModel>.value(value: _vm),
        // ChangeNotifierProvider, NOT plain Provider: the controller is a
        // Listenable and provider's debug assert rejects it otherwise
        // (debugCheckInvalidValueType — crashes every debug build).
        ChangeNotifierProvider<CookingVoiceController>.value(
          value: voiceController,
        ),
        Provider<CookingTimerGate?>.value(
          value: CookingTimerGate(_warnBeforeTimer),
        ),
      ],
      child: _CookingModeContent(
        onRotate: _lifecycle.canRotate ? _lifecycle.toggleOrientation : null,
      ),
    );
  }
}

/// The notice gate the timer sheet awaits before it starts a timer.
class CookingTimerGate {
  const CookingTimerGate(this.beforeStart);

  final Future<void> Function() beforeStart;
}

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

/// The window is low for the text size: a small phone on its side with large
/// text. What stands around the step text then gives it its height.
///
/// The factor is read at a small size: Android 14 leaves sizes from 100 up
/// unscaled, so `scale(300)` would be 300 at every text size.
bool _lowForText(BuildContext context) =>
    MediaQuery.sizeOf(context).height <
    300 * MediaQuery.textScalerOf(context).scale(1);

class _CookingModeContent extends StatelessWidget {
  const _CookingModeContent({this.onRotate});

  /// Null when rotation is not forced, so there is nothing to flip.
  final VoidCallback? onRotate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vm = context.watch<CookingModeViewModel>();
    final voiceController = context.watch<CookingVoiceController>();

    // Cooking mode stands on surface.ink in light mode and on dark-bg
    // in dark mode (cookingBase), so every focus ring in it is paper
    // (tokens.json:155-160).
    return Scaffold(
      backgroundColor: cookingBase(cs),
      body: FocusRingSurface(
        brightness: Brightness.dark,
        child: SafeArea(
          child: Column(
            children: [
              // BUT-1360: cooking offline is the marquee scenario — surface a
              // slim top strip so the cook knows edits/substitutions won't sync.
              // Self-hides (SizedBox.shrink) when online, so the split layout is
              // untouched with a connection.
              LayoutComponents.offlineIndicator(),
              CookingGuestNeeds(
                vm.guestVerdict,
                householdVerdict: vm.householdVerdict,
              ),
              CookingPortionApart(vm.allSwaps),
              _buildTopBar(context, vm, voiceController),
              Expanded(
                child: Stack(
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        // Under 600 px wide (a phone that could not turn,
                        // a split screen, a narrow browser) the panels
                        // stack:
                        // side by side the step row got about a third of
                        // the width and broke "Nästa steg" into letters
                        // (BUT-2261).
                        final stacked =
                            constraints.maxWidth < Breakpoints.mobileLarge;
                        final divider = Container(
                          width: stacked ? null : 1,
                          height: stacked ? 1 : null,
                          color: cs.onPrimary.withValues(alpha: _onInkLine),
                        );
                        return Flex(
                          direction: stacked ? Axis.vertical : Axis.horizontal,
                          crossAxisAlignment: stacked
                              ? CrossAxisAlignment.stretch
                              : CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 35,
                              child: _IngredientsPanel(vm: vm),
                            ),
                            divider,
                            Expanded(
                              flex: 65,
                              child: _InstructionsPanel(vm: vm),
                            ),
                          ],
                        );
                      },
                    ),
                    // Köksbutlern: mic control +
                    // heard-chip overlay the instructions panel, bottom-right.
                    Positioned(
                      right: AppDimensions.space16,
                      // Clear the _StepNavigation bar (~56 px row + padding):
                      // the next-step arrow lives in this exact corner and must
                      // stay tappable under the overlay (review finding #1).
                      bottom: 72,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          VoiceHeardChip(controller: voiceController),
                          const SizedBox(height: AppDimensions.space4),
                          VoiceAssistButton(
                            controller: voiceController,
                            onEnsurePermission: () =>
                                _ensureVoicePermission(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Mic permission (rationale-first via [OsPermissionHelper]) + first-use
  /// model prepare, mirroring [VoicePromptButton]'s established flow.
  /// Returns false — quietly — on any denial or failure; the ordinary
  /// buttons keep working either way.
  Future<bool> _ensureVoicePermission(BuildContext context) async {
    final granted = await OsPermissionHelper.requestWithRationale(
      context: context,
      permission: Permission.microphone,
      rationaleTitle: context.l10n.voiceAssistMicRationaleTitle,
      // Generic body — the menu-specific one misstates purpose here.
      rationaleBody: context.l10n.voiceMicRationaleBody,
      grantLabel: context.l10n.voicePromptMicGrant,
      permanentlyDeniedMessage: context.l10n.voicePromptMicPermanentlyDenied,
      openSettingsLabel: context.l10n.voicePromptOpenSettings,
      gateway: const DefaultPermissionGateway(),
    );
    if (!granted || !context.mounted) return false;

    final modelReady = await ServiceLocator.get<VoiceCaptureService>()
        .prepareModel();
    if (!modelReady) {
      if (context.mounted) {
        // Cooking mode has no typed fallback — the bare string, without
        // the "typing works instead" pointer the text-field surfaces get.
        SnackBarUtils.showInfo(context, context.l10n.voiceAssistUnavailable);
      }
      return false;
    }
    return true;
  }

  Widget _buildTopBar(
    BuildContext context,
    CookingModeViewModel vm,
    CookingVoiceController voiceController,
  ) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      decoration: BoxDecoration(
        color: cookingBase(cs),
        border: Border(
          bottom: BorderSide(color: cs.onPrimary.withValues(alpha: _onInkLine)),
        ),
      ),
      child: Row(
        children: [
          // Recipe title
          Expanded(
            child: Text(
              vm.title,
              style: AppTextStyles.headerTitle.copyWith(
                color: cs.onPrimary,
                // BUT-898: scale with the cooking-mode font-scale toggle
                // so the title matches step text + instruction body
                // (lines 560 + 586). WCAG 1.4.4 (Resize Text).
                fontSize: AppTextStyles.headerTitle.fontSize! * vm.fontScale,
              ),
              maxLines: _lowForText(context) ? 1 : 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _buildSpeakerToggle(context, voiceController),
          const SizedBox(width: AppDimensions.space4),
          if (onRotate != null) ...[
            _OutlinedBarButton(
              onTap: onRotate!,
              semanticLabel: context.l10n.a11yCookingModeRotate,
              child: ButleryIcon(
                ButleryIcons.smartphone,
                color: cs.onPrimary,
                size: AppDimensions.iconSizeM,
              ),
            ),
            const SizedBox(width: AppDimensions.space8),
          ],
          // Text size is a three-option menu (Malin 2026-12-07, del 21 A).
          Builder(
            builder: (buttonContext) => _OutlinedBarButton(
              onTap: () => _showTextSizeMenu(buttonContext, vm),
              semanticLabel: context.l10n.a11yCookingModeFontScale,
              child: Text(
                'A',
                style: AppTextStyles.titleBold.copyWith(color: cs.onPrimary),
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          // Mönster 4 · Modal: cooking mode
          // closes with X and never shows a back arrow beside it.
          _OutlinedBarButton(
            onTap: () => Navigator.maybePop(context),
            semanticLabel: context.l10n.a11yCookingModeClose,
            child: ButleryIcon(
              ButleryIcons.x,
              color: cs.onPrimary,
              size: AppDimensions.iconSizeM,
            ),
          ),
        ],
      ),
    );
  }

  /// Mute toggle for the butler's readouts. Hidden entirely until
  /// [TtsService.init] confirms a Swedish voice is available — muting a
  /// voice that can never speak would be a dead control.
  Widget _buildSpeakerToggle(
    BuildContext context,
    CookingVoiceController voiceController,
  ) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: voiceController,
      builder: (context, _) {
        if (!voiceController.ttsAvailable) return const SizedBox.shrink();
        final muted = voiceController.muted;
        return AppIconButton(
          icon: muted ? ButleryIcons.volumeOff : ButleryIcons.volume,
          color: cs.onPrimary,
          semanticLabel: muted
              ? context.l10n.voiceAssistUnmuteTooltip
              : context.l10n.voiceAssistMuteTooltip,
          onPressed: () => voiceController.muted = !muted,
        );
      },
    );
  }
}

class _OutlinedBarButton extends StatelessWidget {
  const _OutlinedBarButton({
    required this.onTap,
    required this.semanticLabel,
    required this.child,
  });

  final VoidCallback onTap;
  final String semanticLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TappableWrapper(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: ButleryInkBox(
        constraints: const BoxConstraints(
          minWidth: AppDimensions.minTouchTarget,
          minHeight: AppDimensions.minTouchTarget,
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space8),
        child: child,
      ),
    );
  }
}

/// Left panel displaying scaled ingredients with portion controls.
class _IngredientsPanel extends StatelessWidget {
  final CookingModeViewModel vm;

  const _IngredientsPanel({required this.vm});

  // A recipe without portions is made in halves or whole batches (R-87).
  Widget _batchControls(BuildContext context, Color muted) {
    final l10n = context.l10n;
    final makes = vm.recipe.yieldText.orEmptyTrimmed();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppDimensions.space16,
          runSpacing: AppDimensions.space8,
          children: [
            Text(
              l10n.batchAmountLabel,
              style: AppTextStyles.bodyBold.copyWith(color: muted),
            ),
            FocusRingSurface(
              brightness: Theme.of(context).colorScheme.brightness,
              child: BatchStepper(
                batch: vm.batch,
                yieldText: vm.recipe.yieldText,
                onChanged: vm.updateBatch,
              ),
            ),
          ],
        ),
        if (makes.isNotEmpty && scaledYield(makes, 1) == null) ...[
          const SizedBox(height: AppDimensions.space8),
          Text(
            l10n.recipeYield(makes),
            style: AppTextStyles.bodyMedium.copyWith(color: muted),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = AppModeColors.textSecondaryOnInk();
    final line = BorderSide(color: AppModeColors.borderOnInk());
    final l10n = context.l10n;

    return ColoredBox(
      color: cookingBase(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Portion scaler controls
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space12,
            ),
            decoration: BoxDecoration(border: Border(bottom: line)),
            // On a portrait tablet the panel is 35 % of about 800 px, too
            // narrow for label and stepper on one line
            // so the stepper wraps under
            // the label instead of overflowing.
            child: !vm.canScalePortions
                ? _batchControls(context, muted)
                : Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppDimensions.space16,
                    runSpacing: AppDimensions.space8,
                    children: [
                      Text(
                        l10n.cookingModePortions,
                        style: AppTextStyles.bodyBold.copyWith(color: muted),
                      ),
                      // The box is light in both modes' own sense, so its focus rings
                      // follow the theme and not the dark page around it.
                      FocusRingSurface(
                        brightness: cs.brightness,
                        child: BoxedStepper(
                          fewerLabel: l10n.portionDecrease,
                          moreLabel: l10n.portionIncrease,
                          onFewer:
                              vm.currentPortions >
                                  CookingModeViewModel.minPortions
                              ? () => vm.updatePortions(vm.currentPortions - 1)
                              : null,
                          onMore:
                              vm.currentPortions <
                                  CookingModeViewModel.maxPortions
                              ? () => vm.updatePortions(vm.currentPortions + 1)
                              : null,
                          value: Text(
                            '${vm.currentPortions}',
                            style: AppTextStyles.bodyBold.copyWith(
                              color: cs.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          // Ingredient list. It takes only the room it needs, so the step
          // below keeps the rest when the screen stacks the two.
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
                vertical: AppDimensions.space8,
              ),
              children: [
                Semantics(
                  header: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space8,
                    ),
                    decoration: BoxDecoration(border: Border(bottom: line)),
                    // A Wrap, not a Row: at large text the count drops under
                    // the heading instead of squeezing it into a broken word.
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppDimensions.space8,
                        children: [
                          Text(
                            l10n.recipeIngredients.toUpperCase(),
                            style: AppTextStyles.overline.copyWith(
                              color: muted,
                            ),
                          ),
                          Text(
                            l10n.cookingModeIngredientRows(
                              vm.portionLines.values.fold(
                                vm.scaledIngredients.length,
                                (sum, parts) => sum + parts.length - 1,
                              ),
                            ),
                            style: AppTextStyles.bodySmall.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                for (final row in vm.ingredientRows)
                  if (row is IngredientHeadingRow)
                    // Component sub-heading ("Deg", "Fyllning"): a labelled
                    // header, never long-pressable (headings aren't
                    // ingredients).
                    Semantics(
                      header: true,
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: AppDimensions.space16,
                          bottom: AppDimensions.space4,
                        ),
                        child: Text(
                          row.label.toUpperCase(),
                          style: AppTextStyles.overline.copyWith(
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                    )
                  else
                    ..._ingredientRows(context, row as IngredientLineRow, line),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppDimensions.space12,
                  ),
                  child: Row(
                    children: [
                      ButleryIcon(
                        ButleryIcons.refreshCw,
                        size: AppDimensions.iconSizeS,
                        color: muted,
                      ),
                      const SizedBox(width: AppDimensions.space8),
                      Expanded(
                        child: Text(
                          l10n.cookingModeSwapHint,
                          style: AppTextStyles.bodySmall.copyWith(color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One row, or one for each portion's food where the row is split.
  Iterable<Widget> _ingredientRows(
    BuildContext context,
    IngredientLineRow line,
    BorderSide rule,
  ) {
    final parts = vm.portionLines[line.ingredientIndex];
    return parts == null
        ? [_ingredientRow(context, line, rule)]
        : [
            for (final part in parts)
              _ingredientRow(context, line, rule, part: part),
          ];
  }

  Widget _ingredientRow(
    BuildContext context,
    IngredientLineRow line,
    BorderSide rule, {
    PortionLine? part,
  }) {
    final cs = Theme.of(context).colorScheme;
    final split = splitIngredientQuantity(part?.text ?? line.text);
    // What is said of the row as the others have it is not said of one
    // person's own food.
    final own = part?.share != null;
    final replaced = own ? null : vm.swapsByRow[line.ingredientIndex]?.original;
    final pick = own ? null : vm.weekPicks[line.ingredientIndex];
    final portionNote = part == null
        ? null
        : context.l10n.portionLineFor(
            part.share == null
                ? portionCount(context.l10n, part.portions)
                : shareWho(context.l10n, part.share),
          );
    final said = [
      ?portionNote,
      if (replaced != null)
        context.l10n.adaptInsteadOf(lowered(replaced))
      else if (pick != null)
        context.l10n.choiceChosenForWeek(pick),
    ];
    final note = said.isEmpty ? null : said.join(' · ');
    void swap() => _showSubstitutionSheet(context, vm, line.ingredientIndex);
    // One node with the whole line, as before the amount got its own column,
    // read as shown ("1,5 dl", not "1 1/2 dl").
    return Semantics(
      label: [
        split.quantity.isEmpty
            ? part?.text ?? line.text
            : '${split.quantity} ${split.name}',
        ?note,
      ].join(', '),
      excludeSemantics: true,
      onLongPress: swap,
      child: GestureDetector(
        // BUT-202: long-press → substitution suggestions sheet.
        // BUT-948 exception: long-press activates substitutions
        // (feature affordance), not multi-select.
        behavior: HitTestBehavior.opaque,
        onLongPress: swap,
        // BUT-2194: a row is a control (long press), so it is at least 48 dp
        // tall (tokens.json touchTarget).
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppDimensions.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
          decoration: BoxDecoration(border: Border(bottom: rule)),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final quantityWidth = math.min(
                _quantityColumnWidth *
                    MediaQuery.textScalerOf(context).scale(1),
                constraints.maxWidth * 0.4,
              );
              final nameStyle = AppTextStyles.bodyLarge.copyWith(
                color: cs.onPrimary,
              );
              // At large text the amount column leaves the name a sliver and
              // breaks its words, so the amount goes above the name.
              final stacked =
                  split.quantity.isNotEmpty &&
                  isLargeText(context) &&
                  widestWord(context, [split.name], nameStyle) >
                      constraints.maxWidth - quantityWidth;
              final amount = Text(
                split.quantity,
                style: AppTextStyles.bodyLargeBold.copyWith(
                  color: cs.onPrimary,
                ),
              );
              final name = note == null
                  ? Text(split.name, style: nameStyle)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(split.name, style: nameStyle),
                        Text(
                          note,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppModeColors.textSecondaryOnInk(),
                          ),
                        ),
                      ],
                    );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [amount, name],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (split.quantity.isNotEmpty)
                    SizedBox(width: quantityWidth, child: amount),
                  Expanded(child: name),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Why this line gets no "Byt i receptet", or null when it does.
  String? _whyNotReplace(
    BuildContext context,
    CookingModeViewModel vm,
    int index,
  ) {
    final recipe = vm.recipe;
    if (vm.isSwappedForWeek(index)) {
      return context.l10n.cookingModeSubstitutionWeekSwap;
    }
    final userId = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    if (!canSaveSwap(recipe, userId)) {
      return context.l10n.cookingModeSubstitutionNotYours;
    }
    const probe = IngredientSubstitution(name: 'x', ratio: 1);
    if (swappedIngredientLine(recipe.ingredients[index], probe) == null) {
      return context.l10n.cookingModeSubstitutionUnreadable;
    }
    return null;
  }

  /// BUT-202: Fetches substitution suggestions and opens the bottom sheet.
  /// If the user selects a substitute, route the replace through
  /// [UnifiedRecipeService.updateIngredient] — reuses the existing edit
  /// path, no new repository method this sprint.
  Future<void> _showSubstitutionSheet(
    BuildContext context,
    CookingModeViewModel vm,
    int index,
  ) async {
    final service = ServiceLocator.tryGet<SubstitutionSuggestionService>();
    final recipeService = ServiceLocator.tryGet<UnifiedRecipeService>();
    final ingredientLine = vm.scaledIngredients[index];
    final cannotReplace = _whyNotReplace(context, vm, index);

    // One that cannot stand in the line ("4 kycklingfiléer") is left out,
    // unless nothing here can be replaced and the list is for reading.
    final extraAvoided = vm.householdAllergens;
    final guestNeeds = vm.guestNeedsKeys;
    final offered = service == null
        ? const <IngredientSubstitution>[]
        : (extraAvoided != null || guestNeeds.isNotEmpty)
        ? await service.suggestForAvoided(
            ingredientLine,
            extraAvoided: extraAvoided,
            guestNeeds: guestNeeds,
          )
        : await service.suggestFor(ingredientLine);
    final suggestions = [
      for (final swap in offered)
        if (cannotReplace != null ||
            swappedIngredientLine(vm.recipe.ingredients[index], swap) != null)
          swap,
    ];

    // BUT-1360: the lexicon lookup needs Firestore, so an empty result while
    // offline almost always means "couldn't reach the data" rather than "no
    // substitutes exist". Surface that explicitly. Only consulted when the list
    // is empty — cached suggestions still render normally offline.
    final isOffline =
        suggestions.isEmpty &&
        ServiceLocator.tryGet<ConnectivityMonitoringService>()
                ?.isConnectedToInternet ==
            false;

    if (!context.mounted) return;

    final chosen = await SubstitutionBottomSheet.show(
      context: context,
      ingredientName: ingredientLine,
      suggestions: suggestions,
      isOffline: isOffline,
      cannotReplaceReason: cannotReplace,
    );

    if (chosen == null) return;
    if (!context.mounted) return;

    // Graceful degradation: if the recipe service isn't resolvable (e.g. in
    // a constrained test harness), log and toast rather than throwing.
    if (recipeService == null) {
      SnackBarUtils.showInfo(context, context.l10n.cookingModeOpenEditToSwap);
      return;
    }

    await persistCookingSubstitution(
      context,
      recipeService,
      recipe: vm.recipe,
      index: index,
      swap: chosen,
      onRecipeChanged: vm.replaceRecipe,
    );
  }
}

/// Right panel with step navigation and active step highlighting.
class _InstructionsPanel extends StatefulWidget {
  final CookingModeViewModel vm;

  const _InstructionsPanel({required this.vm});

  @override
  State<_InstructionsPanel> createState() => _InstructionsPanelState();
}

class _InstructionsPanelState extends State<_InstructionsPanel> {
  late int _lastStepIndex;

  CookingModeViewModel get vm => widget.vm;

  @override
  void initState() {
    super.initState();
    _lastStepIndex = vm.currentStepIndex;
    vm.addListener(_onViewModelChanged);
  }

  @override
  void dispose() {
    vm.removeListener(_onViewModelChanged);
    super.dispose();
  }

  void _onViewModelChanged() {
    if (!mounted) return;
    if (_lastStepIndex != vm.currentStepIndex) _announceCurrentStep();
  }

  void _announceCurrentStep() {
    final index = vm.currentStepIndex;
    _lastStepIndex = index;
    SemanticsService.sendAnnouncement(
      View.of(context),
      context.l10n.cookingModeStepAnnounce(index + 1, vm.instructions[index]),
      TextDirection.ltr,
    );
  }

  /// BUT-406: Opens the step-timer bottom sheet. Duration is prefilled from
  /// the instruction text when a Swedish time phrase is detected; otherwise
  /// defaults to 5 minutes. The DI-registered [StepTimerService] is reused
  /// across openings so re-entry doesn't reset a running timer.
  void _openStepTimer(
    BuildContext context,
    int stepIndex,
    String instruction, {
    bool autoStart = true,
  }) {
    final parsed = parseSwedishDuration(instruction);
    final duration = parsed ?? const Duration(minutes: 5);
    final service = ServiceLocator.get<StepTimerService>();
    // The notification notice comes before the timer starts (P6-U07).
    final gate = Provider.of<CookingTimerGate?>(context, listen: false);
    // BUT-1242: one timer per step so several can run at once.
    final timerId = 'step-$stepIndex';

    showButlerySheet<void>(
      context: context,
      builder: (sheetContext) => StepTimerWidget(
        service: service,
        timerId: timerId,
        initialDuration: duration,
        beforeStart: gate?.beforeStart,
        autoStart: autoStart,
        sourcePhrase: parsed != null ? instruction : null,
      ),
    );
  }

  /// A tap on the time in a step (Malin 2026-12-07, del 20 B): it starts the
  /// timer, and then pauses, resumes or clears it, with no sheet. Holding the
  /// step opens the small sheet for changing the time.
  Future<void> _onStepTimerTap(
    BuildContext context,
    int stepIndex,
    String instruction,
    DurationMatch match,
  ) async {
    final service = ServiceLocator.get<StepTimerService>();
    final id = 'step-$stepIndex';
    final entry = service.currentTimers.where((e) => e.id == id).firstOrNull;
    if (entry == null) {
      final gate = Provider.of<CookingTimerGate?>(context, listen: false);
      await gate?.beforeStart();
      // A second tap during the await must not restart the timer the first started.
      if (service.currentTimers.any((e) => e.id == id)) return;
      service.startTimer(id: id, duration: match.duration, label: instruction);
    } else if (entry.isRunning) {
      service.pauseTimer(id);
    } else if (entry.isPaused) {
      service.resumeTimer(id);
    } else {
      service.resetTimer(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final index = vm.currentStepIndex;
    final timerService = ServiceLocator.get<StepTimerService>();
    final stepSwaps = vm.stepSwaps;

    return ColoredBox(
      color: cookingBase(cs),
      child: Column(
        children: [
          // BUT-1242: overview of all concurrently-running step timers.
          ActiveTimersStrip(
            service: ServiceLocator.get<StepTimerService>(),
            onTapTimer: (index) =>
                _openStepTimer(context, index, vm.instructions[index]),
          ),
          // BUT-1199: first-use hint for the long-press-step → timer gesture.
          // The step text keeps the height on a low window and under a guest
          // warning. Unmounted, the hint is not counted as seen.
          if (!_lowForText(context) &&
              vm.guestVerdict == null &&
              vm.householdVerdict == null)
            SwipeHintBanner(
              seenKey: SwipeHintBanner.cookingStepSeenKey,
              icon: ButleryIcons.hand,
              message: context.l10n.cookingStepHintText,
              onInk: true,
            ),
          if (stepSwaps.unplaced.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
              ),
              child: SwapNotes(stepSwaps.unplaced, color: cs.onPrimary),
            ),
          Expanded(
            child: SingleChildScrollView(
              // Room at the end, so the last line can be scrolled clear of
              // the microphone that lies over this area.
              padding: const EdgeInsets.all(AppDimensions.space16).copyWith(
                top: _lowForText(context) ? AppDimensions.space4 : null,
                bottom: VoiceAssistButton.edge + AppDimensions.space16,
              ),
              child: RecipeStepTimerBuilder(
                service: timerService,
                timerId: 'step-$index',
                builder: (context, chip) => CookingStepCard(
                  swaps: index < stepSwaps.bySteps.length
                      ? stepSwaps.bySteps[index]
                      : const [],
                  stepIndex: index,
                  totalSteps: vm.totalSteps,
                  instruction: vm.instructions[index],
                  section: vm.stepSection(index),
                  nextInstruction: vm.hasNextStep
                      ? vm.instructions[index + 1]
                      : null,
                  quantityMarks: vm.stepQuantities[index],
                  fontScale: vm.fontScale,
                  tightTop: _lowForText(context),
                  timerChip: chip,
                  // The chip carries the clock when the step has a phrase.
                  countdown:
                      parseSwedishDurationMatch(vm.instructions[index]) == null
                      ? StepCountdownLine(
                          service: timerService,
                          timerId: 'step-$index',
                        )
                      : null,
                  onTimerTap: (match) => _onStepTimerTap(
                    context,
                    index,
                    vm.instructions[index],
                    match,
                  ),
                  onLongPress: () => _openStepTimer(
                    context,
                    index,
                    vm.instructions[index],
                    autoStart: false,
                  ),
                ),
              ),
            ),
          ),
          CookingStepNavigation(
            vm: vm,
            onFinish: () {
              CookingStepMemory.clear(vm.recipe.id);
              Navigator.of(context).pop(
                CookedAmount(portions: vm.currentPortions, batch: vm.batch),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// The step row at the foot of the instructions: previous step, the step
/// counter and the view's one saffron action, "Nästa steg".
///
/// Public so its states can be proven without the whole view, which locks
/// the orientation and the screen in initState.
class CookingStepNavigation extends StatelessWidget {
  final CookingModeViewModel vm;

  /// "Klart" on the last step: returns to the recipe, which counts it as
  /// cooked. Null keeps the last step's action
  /// disabled.
  final VoidCallback? onFinish;

  const CookingStepNavigation({required this.vm, this.onFinish, super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      color: cookingBase(cs),
      child: Row(
        children: [
          _NavButton(
            icon: ButleryIcons.arrowLeft,
            label: context.l10n.cookingModePreviousStep,
            onPressed: vm.hasPreviousStep ? vm.previousStep : null,
          ),
          const SizedBox(width: AppDimensions.space8),
          // It fills the rest of the row,
          // with the arrow after the
          // label. The finite minimum keeps it layoutable inside a Row.
          Expanded(
            child: vm.isOnLastStep && onFinish != null
                ? HeroButton(
                    key: const ValueKey('cooking-mode-finish'),
                    iconAtEnd: true,
                    minimumSize: const Size(
                      AppDimensions.minTouchTarget,
                      AppDimensions.buttonVisualHeight,
                    ),
                    onPressed: () {
                      AppHaptics.light();
                      onFinish!();
                    },
                    icon: ButleryIcons.check,
                    label: context.l10n.cookingDone,
                  )
                : HeroButton(
                    key: const ValueKey('cooking-mode-next-step'),
                    iconAtEnd: true,
                    minimumSize: const Size(
                      AppDimensions.minTouchTarget,
                      AppDimensions.buttonVisualHeight,
                    ),
                    onPressed: vm.hasNextStep
                        ? () {
                            AppHaptics.light();
                            vm.nextStep();
                          }
                        : null,
                    icon: ButleryIcons.arrowRight,
                    label: context.l10n.cookingModeNextStep,
                  ),
          ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  const _NavButton({required this.icon, required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onPressed != null;

    return TappableWrapper(
      onTap: enabled
          ? () {
              AppHaptics.light();
              onPressed!();
            }
          : null,
      enabled: enabled,
      semanticLabel: label,
      child: ButleryInkBox(
        width: AppDimensions.minTouchTarget,
        height: AppDimensions.minTouchTarget,
        child: ButleryIcon(
          icon,
          color: enabled ? cs.onPrimary : _disabledOnInk,
          size: AppDimensions.iconSizeL,
        ),
      ),
    );
  }
}

/// Decorative lines on surface.ink: paper at the ladder's lowest on-ink
/// step (tokens.json:40-53 opacityLadder.onInk 0.18). A divider, never a
/// state.
const double _onInkLine = 0.18;

const double _quantityColumnWidth = 84;

/// A disabled control on the cooking-mode base, in both modes:
/// text.disabled.onInk #93A48D, never paper at an opacity. It measures 4.73:1
/// on ink #24382C (light base), above the 4.5:1 the P4-U06 test plan asks for and the
/// 3:1 disabled floor (tokens.json contrastPolicy).
final Color _disabledOnInk = AppModeColors.textDisabledOnInk();

/// Saves the swap and offers Ångra; a swap writes to the recipe for good, so
/// the way back is on the confirmation itself.
///
/// P5-U09: the failure is the three-part failure snackbar
/// (content-style-guide.md:87-97): the swap was not saved, the recipe is
/// unchanged, and Försök igen saves the same swap again. The service reports
/// most failures by returning false rather than throwing
/// (personal_recipe_module.dart), so false is a failure too.
@visibleForTesting
Future<void> persistCookingSubstitution(
  BuildContext context,
  UnifiedRecipeService recipeService, {
  required Recipe recipe,
  required int index,
  required IngredientSubstitution swap,
  ValueChanged<Recipe>? onRecipeChanged,
}) async {
  IngredientSwapUndo? undo;
  var stale = false;
  try {
    undo = await applyIngredientSwap(
      recipeService,
      recipe: recipe,
      index: index,
      swap: swap,
    );
  } on IngredientLineChanged {
    stale = true;
  } catch (e) {
    AppLogger.error('Cooking-mode ingredient substitution failed', e);
  }
  if (!context.mounted) return;
  // A failure stays until tapped; the new outcome replaces it rather than
  // queueing behind it, so a later success is not hidden by a stale error.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  void publish() {
    final saved = recipeService.getRecipeById(recipe.id);
    if (saved != null) onRecipeChanged?.call(saved);
  }

  final restore = undo;
  if (restore != null) {
    publish();
    SnackBarUtils.showUndo(
      context,
      context.l10n.cookingModeSubstitutionApplied,
      onUndo: () => _undoCookingSubstitution(context, restore, publish),
    );
    return;
  }
  // The line changed elsewhere: show what the recipe holds now, no retry.
  if (stale) publish();
  SnackBarUtils.showFailure(
    context,
    what: context.l10n.cookingModeSubstitutionFailed,
    preserved: context.l10n.cookingModeRecipeUnchanged,
    action: stale
        ? null
        : FailureAction.retry(
            () => persistCookingSubstitution(
              context,
              recipeService,
              recipe: recipe,
              index: index,
              swap: swap,
              onRecipeChanged: onRecipeChanged,
            ),
          ),
  );
}

Future<void> _undoCookingSubstitution(
  BuildContext context,
  IngredientSwapUndo restore,
  VoidCallback publish,
) async {
  var restored = false;
  try {
    restored = await restore();
  } catch (e) {
    AppLogger.error('Undoing the ingredient substitution failed', e);
  }
  if (!context.mounted) return;
  if (restored) {
    publish();
    return;
  }
  SnackBarUtils.showFailure(
    context,
    what: context.l10n.ingredientSwapUndoFailed,
  );
}
