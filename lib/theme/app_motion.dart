import 'package:flutter/animation.dart';

/// The design system's motion tokens (tokens.json `motion`). Under reduced
/// motion the end state shows at once: pass a duration through
/// `respectingMotion(context)`, or skip the controller's `forward()`.
class AppMotion {
  AppMotion._();

  /// motion.durations.fast
  static const Duration fast = Duration(milliseconds: 100);

  /// motion.durations.micro
  static const Duration micro = Duration(milliseconds: 180);

  /// motion.durations.standard
  static const Duration standard = Duration(milliseconds: 240);

  /// motion.durations.clocheLift: the cloche rising.
  static const Duration clocheLift = Duration(milliseconds: 550);

  /// motion.durations.clocheReturn: the cloche coming back down.
  static const Duration clocheReturn = Duration(milliseconds: 200);

  /// motion.durations.splashLoop: one loop of the start screen.
  static const Duration splashLoop = Duration(milliseconds: 5000);

  /// motion.durations.pulse: one loop of a pulsing indicator (produktbeslut
  /// R7-4 = B).
  static const Duration pulse = Duration(milliseconds: 1200);

  /// Half of [pulse], derived and not a token: a pulse that runs
  /// `repeat(reverse: true)` takes this each way, so one loop is [pulse]
  /// (produktbeslut R8-9 = A).
  static const Duration pulseHalf = Duration(milliseconds: 600);

  /// motion.pressScale: the size a pressed button, chip, card or row shrinks to.
  static const double pressScale = 0.98;

  /// motion.pressScalePhoto: the size a pressed photo tile shrinks to
  /// (produktbeslut R8-4 = C).
  static const double pressScalePhoto = 0.97;

  /// motion.easing.standard: cubic-bezier(0.3, 0.9, 0.3, 1).
  static const Curve curve = Cubic(0.3, 0.9, 0.3, 1);

  /// motion.easing.exit: cubic-bezier(0.4, 0, 1, 1), for what leaves.
  static const Curve exitCurve = Cubic(0.4, 0, 1, 1);

  /// motion.easing.ceremony: cubic-bezier(0.3, 0, 0.15, 1).
  static const Curve ceremonyCurve = Cubic(0.3, 0, 0.15, 1);
}
