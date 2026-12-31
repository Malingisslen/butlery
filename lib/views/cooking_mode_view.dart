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

part 'cooking_session_lifecycle.dart';
part 'cooking_no_steps_state.dart';
part 'cooking_mode_controls.dart';
part 'cooking_ingredients_panel.dart';
part 'cooking_instructions_panel.dart';
part 'cooking_ingredient_swaps.dart';

/// How cooking mode was left without cooking, returned to the view that
/// pushed it. "Klart" on the last step returns the [CookedAmount] instead.
///
/// - [editRecipe]: "Skriv stegen" from a recipe without steps.
/// - [saveCopy]: "Spara min kopia" from someone else's recipe without steps
///   (Q6-05 = C): the user's own copy, never an edit of theirs.
/// - [toShoppingList]: "Till inköpslistan" from a recipe without steps
enum CookingModeExit { editRecipe, saveCopy, toShoppingList }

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

/// The window is low for the text size: a small phone on its side with large
/// text. What stands around the step text then gives it its height.
///
/// The factor is read at a small size: Android 14 leaves sizes from 100 up
/// unscaled, so `scale(300)` would be 300 at every text size.
bool _lowForText(BuildContext context) =>
    MediaQuery.sizeOf(context).height <
    300 * MediaQuery.textScalerOf(context).scale(1);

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
