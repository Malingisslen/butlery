part of 'cooking_mode_view.dart';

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
