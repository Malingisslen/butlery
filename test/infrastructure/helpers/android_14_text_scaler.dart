import 'package:flutter/painting.dart';

/// 200 % text the way Android 14 and later do it: small sizes double, large
/// ones grow less, and from 100 up nothing grows.
class Android14TextScaler extends TextScaler {
  const Android14TextScaler();

  static const double _doubledUpTo = 20;
  static const double _unscaledFrom = 100;

  @override
  double scale(double fontSize) {
    if (fontSize <= _doubledUpTo) return fontSize * 2;
    if (fontSize >= _unscaledFrom) return fontSize;
    final share = (fontSize - _doubledUpTo) / (_unscaledFrom - _doubledUpTo);
    return _doubledUpTo * 2 + share * (_unscaledFrom - _doubledUpTo * 2);
  }

  @override
  // Required by the interface, and deprecated there.
  // ignore: deprecated_member_use
  double get textScaleFactor => 2;
}
