// The hand-written theme mirrors (AppDimensions, AppMotion) hold the same
// numbers as design/tokens.json. Colours are generated and held by
// token_parity_test, opacity by app_opacity_test, shadows by
// app_shadows_test; this file holds the rest. A token changed in
// tokens.json without its Dart member (or the reverse) reddens here.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';

Map<String, dynamic> _tokens() =>
    jsonDecode(File('design/tokens.json').readAsStringSync())
        as Map<String, dynamic>;

double _px(Object v) => double.parse('$v'.replaceAll('px', ''));

void main() {
  final t = _tokens();
  final space = t['space'] as Map<String, dynamic>;

  test('the spacing scale is the Dart space steps, and only those', () {
    final scale = (space['scale'] as List).cast<num>();
    final dart = <double>[
      AppDimensions.space4,
      AppDimensions.space8,
      AppDimensions.space12,
      AppDimensions.space16,
      AppDimensions.space24,
      AppDimensions.space32,
    ];
    expect(dart, scale.map((n) => n.toDouble()).toList());
  });

  test('the layout margin is the token at every width', () {
    final margins = (space['layoutMargin'] as Map).values.cast<num>();
    expect(margins.toSet(), {AppDimensions.layoutMargin});
  });

  test('the radius scale equals space.radius', () {
    final radius = space['radius'] as Map<String, dynamic>;
    expect(
      {
        'sharp': AppDimensions.radiusSharp,
        'knob': AppDimensions.radiusKnob,
        'control': AppDimensions.radiusControl,
        'card': AppDimensions.radiusCard,
        'pill': AppDimensions.radiusPill,
      },
      {
        for (final k in ['sharp', 'knob', 'control', 'card', 'pill'])
          k: (radius[k] as num).toDouble(),
      },
    );
  });

  test('touch target, focus ring and the locked control edges', () {
    final controls = t['controls'] as Map<String, dynamic>;
    final lines = controls['lines'] as Map<String, dynamic>;
    final ring = (t['semantic'] as Map)['focusRing'] as Map;
    expect(AppDimensions.minTouchTarget, (t['touchTarget'] as Map)['min']);
    expect(AppDimensions.focusRingWidth, _px(ring['width'] as Object));
    expect(AppDimensions.focusRingOffset, _px(ring['offset'] as Object));
    expect(AppDimensions.borderWidthStandard, lines['hairline']);
    expect(AppDimensions.borderWidthOutlinedEdge, lines['outlinedEdge']);
    expect(AppDimensions.borderWidthEmphasis, lines['emphasis']);
    expect(AppDimensions.borderWidthAccentEdge, lines['accentEdge']);
    expect(AppDimensions.borderWidthMarker, lines['marker']);
    expect(
      AppDimensions.checkboxRadius,
      (controls['checkbox'] as Map)['radius'],
    );
  });

  test('motion durations and the standard curve equal tokens.json', () {
    final motion = t['motion'] as Map<String, dynamic>;
    final d = motion['durations'] as Map<String, dynamic>;
    Duration ms(String k) => Duration(milliseconds: (d[k] as num).toInt());
    expect(AppMotion.fast, ms('fast'));
    expect(AppMotion.micro, ms('micro'));
    expect(AppMotion.standard, ms('standard'));
    expect(AppMotion.splashLoop, ms('splashLoop'));
    expect(AppMotion.pulse, ms('pulse'));
    final easing = (motion['easing'] as Map)['standard'] as String;
    final p = RegExp(
      r'cubic-bezier\(([^)]*)\)',
    ).firstMatch(easing)!.group(1)!.split(',').map(double.parse).toList();
    final curve = AppMotion.curve as Cubic;
    expect([curve.a, curve.b, curve.c, curve.d], p);
  });
}
