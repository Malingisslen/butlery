part of 'cooking_mode_view.dart';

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
