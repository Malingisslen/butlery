part of 'cooking_mode_view.dart';

/// Below this height, under an allergy notice, the microphone reaches up to the
/// step text.
const double _microphoneReachesText = VoiceAssistButton.edge * 3.5;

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
            child: LayoutBuilder(
              builder: (context, area) => SingleChildScrollView(
                // Room at the end, so the last line can be scrolled clear of
                // the microphone that lies over this area.
                padding: const EdgeInsets.all(AppDimensions.space16).copyWith(
                  top: _lowForText(context) ? AppDimensions.space4 : null,
                  bottom: VoiceAssistButton.edge + AppDimensions.space16,
                  // In a short area the end room is not enough: the microphone
                  // lies over the step's first lines before any scrolling.
                  // Upright, the step header has no width to give.
                  right:
                      (vm.guestVerdict != null ||
                              vm.householdVerdict != null) &&
                          area.maxHeight < _microphoneReachesText &&
                          MediaQuery.orientationOf(context) ==
                              Orientation.landscape
                      ? VoiceAssistButton.edge + AppDimensions.space16
                      : null,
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
                        parseSwedishDurationMatch(vm.instructions[index]) ==
                            null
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
