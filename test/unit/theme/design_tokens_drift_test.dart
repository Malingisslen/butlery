// The hand-written theme mirrors (AppDimensions, AppMotion) hold the same
// numbers as design/tokens.json. Colours are generated and held by
// token_parity_test, opacity by app_opacity_test, shadows by
// app_shadows_test (colour); this file holds the rest, shadow geometry included. A token changed in
// tokens.json without its Dart member (or the reverse) reddens here.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';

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
        'button': AppDimensions.radiusButton,
        'card': AppDimensions.radiusCard,
        'field': AppDimensions.radiusField,
        'snackbar': AppDimensions.radiusSnackBar,
        'dialog': AppDimensions.radiusDialog,
        'sheet': AppDimensions.radiusSheet,
        'pill': AppDimensions.radiusPill,
      },
      {for (final k in radius.keys) k: (radius[k] as num).toDouble()},
    );
  });

  final controls = t['controls'] as Map<String, dynamic>;
  final lines = controls['lines'] as Map<String, dynamic>;
  final ring = (t['semantic'] as Map)['focusRing'] as Map;
  final badge = controls['badge'] as Map;
  final statusPill = controls['statusPill'] as Map;
  final compact = controls['chipCompactInField'] as Map;
  EdgeInsets xy(Map m) => EdgeInsets.symmetric(
    horizontal: (m['paddingX'] as num).toDouble(),
    vertical: (m['paddingY'] as num).toDouble(),
  );
  final scale = (space['scale'] as List).cast<num>();
  final radius = space['radius'] as Map<String, dynamic>;
  final avatarScale = (controls['avatarScale'] as List).cast<num>();

  // AppDimensions name -> (Dart value, tokens.json value). The guard below
  // requires every other constant to be in [_allowed].
  final pinned = <String, (Object, Object)>{
    'space4': (AppDimensions.space4, scale[0]),
    'avatarSizeM': (AppDimensions.avatarSizeM, avatarScale[1]),
    'space8': (AppDimensions.space8, scale[1]),
    'space12': (AppDimensions.space12, scale[2]),
    'space16': (AppDimensions.space16, scale[3]),
    'space24': (AppDimensions.space24, scale[4]),
    'space32': (AppDimensions.space32, scale[5]),
    'spacingXs': (AppDimensions.spacingXs, scale[0]),
    'spacingSm': (AppDimensions.spacingSm, scale[1]),
    'spacingMd': (AppDimensions.spacingMd, scale[3]),
    'spacingLg': (AppDimensions.spacingLg, scale[4]),
    'spacingXl': (AppDimensions.spacingXl, scale[5]),
    'layoutMargin': (
      AppDimensions.layoutMargin,
      (space['layoutMargin'] as Map).values.first,
    ),
    'radiusSharp': (AppDimensions.radiusSharp, radius['sharp']),
    'radiusKnob': (AppDimensions.radiusKnob, radius['knob']),
    'radiusControl': (AppDimensions.radiusControl, radius['control']),
    'radiusCard': (AppDimensions.radiusCard, radius['card']),
    'radiusPill': (AppDimensions.radiusPill, radius['pill']),
    'radiusButton': (AppDimensions.radiusButton, radius['button']),
    'radiusField': (AppDimensions.radiusField, radius['field']),
    'radiusSnackBar': (AppDimensions.radiusSnackBar, radius['snackbar']),
    'radiusDialog': (AppDimensions.radiusDialog, radius['dialog']),
    'radiusSheet': (AppDimensions.radiusSheet, radius['sheet']),
    'buttonVisualHeight': (
      AppDimensions.buttonVisualHeight,
      (controls['button'] as Map)['minHeight'] as Object,
    ),
    'focusRingWidth': (
      AppDimensions.focusRingWidth,
      _px(ring['width'] as Object),
    ),
    'focusRingOffset': (
      AppDimensions.focusRingOffset,
      _px(ring['offset'] as Object),
    ),
    'minTouchTarget': (
      AppDimensions.minTouchTarget,
      (t['touchTarget'] as Map)['min'],
    ),
    'borderWidthThin': (AppDimensions.borderWidthThin, lines['thin']),
    'strokeWidth05': (AppDimensions.strokeWidth05, lines['thin']),
    'borderWidthStandard': (
      AppDimensions.borderWidthStandard,
      lines['hairline'],
    ),
    'borderWidthOutlinedEdge': (
      AppDimensions.borderWidthOutlinedEdge,
      lines['outlinedEdge'],
    ),
    'borderWidthEmphasis': (
      AppDimensions.borderWidthEmphasis,
      lines['emphasis'],
    ),
    'borderWidthAccentEdge': (
      AppDimensions.borderWidthAccentEdge,
      lines['accentEdge'],
    ),
    'borderWidthMarker': (AppDimensions.borderWidthMarker, lines['marker']),
    'badgePaddingX': (AppDimensions.badgePaddingX, badge['paddingX']),
    'badgePaddingY': (AppDimensions.badgePaddingY, badge['paddingY']),
    'badgePadding': (AppDimensions.badgePadding, xy(badge)),
    'statusPillPadding': (AppDimensions.statusPillPadding, xy(statusPill)),
    'chipCompactInFieldPadding': (
      AppDimensions.chipCompactInFieldPadding,
      xy(compact),
    ),
  };

  test('every pinned AppDimensions constant equals its token', () {
    for (final e in pinned.entries) {
      final (dart, token) = e.value;
      final want = token is num ? token.toDouble() : token;
      expect(dart, want, reason: e.key);
    }
  });

  test('every AppDimensions constant is pinned or on the allowlist', () {
    final declared = RegExp(r'static const\s+[\w<>?]+\s+(\w+)')
        .allMatches(File('lib/theme/app_dimensions.dart').readAsStringSync())
        .map((m) => m.group(1)!)
        .toSet();
    final known = {...pinned.keys, ..._allowed};
    expect(
      declared.difference(known),
      isEmpty,
      reason:
          'A new constant is pinned to tokens.json in `pinned`, or named in '
          '_allowed with the reason it has no token.',
    );
    expect(
      _allowed.difference(declared),
      isEmpty,
      reason: 'An allowlisted name no longer exists: remove it.',
    );
    expect(_allowed.intersection(pinned.keys.toSet()), isEmpty);
  });

  test('AvatarCircle steps are steps of the avatarScale token', () {
    for (final step in AvatarCircleSize.values) {
      expect(avatarScale, contains(step.pixels), reason: step.name);
    }
  });

  test('shadow layers equal tokens.json shadows', () {
    final shadows = t['shadows'] as Map<String, dynamic>;
    final dart = {
      'card': AppShadows.cardLayers,
      'elevated': AppShadows.elevatedLayers,
      'floating': AppShadows.floatingLayers,
    };
    for (final e in dart.entries) {
      final layers = ((shadows[e.key] as Map)['layers'] as List).cast<Map>();
      expect(e.value.length, layers.length, reason: e.key);
      for (var i = 0; i < layers.length; i++) {
        final l = e.value[i];
        final m = layers[i];
        expect(
          [l.alpha, l.blur, l.dx, l.dy, l.spread],
          [
            m['alpha'],
            m['blur'],
            m['dx'],
            m['dy'],
            m['spread'],
          ].map((v) => (v as num).toDouble()).toList(),
          reason: '${e.key}[$i]',
        );
      }
    }
  });

  test('AppShadows paints each layer with its own blur and offset', () {
    final painted = {
      'elevated': (AppShadows.elevated, AppShadows.elevatedLayers),
      'floating': (AppShadows.floating, AppShadows.floatingLayers),
    };
    for (final e in painted.entries) {
      final (shadows, layers) = e.value;
      expect(shadows.length, layers.length, reason: e.key);
      for (var i = 0; i < layers.length; i++) {
        final l = layers[i];
        final s = shadows[i];
        expect(s.blurRadius, l.blur, reason: '${e.key}[$i] blur');
        expect(s.offset, Offset(l.dx, l.dy), reason: '${e.key}[$i] offset');
      }
    }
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

// Constants with no counterpart in tokens.json, by the reason they have none.
// Moving one to a token means moving it to `pinned` above.
const _allowedList = <String>[
  // alias or EdgeInsets/Duration built from spacing steps, no token of its own
  'spacingXxl',
  'spacingM',
  'spacingL',
  'spacingXxxl',
  'paddingS',
  'paddingM',
  'paddingL',
  'elevationLow',
  'elevationMedium',
  'elevationHigh',
  'snackbarDuration',
  'inputDebounce',
  'screenPadding',
  'paddingMd',
  'listItemPadding',
  'paddingAll4',
  'paddingAll8',
  'paddingAll12',
  'paddingAll16',
  'paddingAll32',
  'paddingVertical4',
  'paddingVertical8',
  'paddingSymmetric12x8',
  'paddingSymmetric16x8',
  'paddingSymmetric16x12',
  'paddingOnlyTop8',
  'paddingOnlyTop12',
  'paddingOnlyBottom4',
  'paddingOnlyStart8',
  // icon, glyph, avatar, image and illustration size, a drawn size not in the token scales
  'iconSizeS',
  'iconSizeM',
  'iconSizeL',
  'iconSizeXl',
  'iconSizeXxl',
  'iconSizeHero',
  'iconSizeAction',
  'iconSizeDisplay',
  'iconSizeInfo',
  'iconSizeXs',
  'ratingStarSize',
  'iconSize14',
  'iconSize18',
  'iconSize28',
  'iconSizeXXXl',
  'strokeWidth2',
  'dotSize',
  'iconSizeEmptyState',
  'imageSizeThumbnail',
  'recipeImageHeight',
  'thumbnailLargeSize',
  'imageHeightMedium',
  'imageSizeCard',
  'imageSizeHero',
  'heightThumbnail',
  'bottomNavHomeIconSize',
  'bottomNavIconSlot',
  'bottomNavAddIconSize',
  'emojiGlyphInline',
  'emojiGlyphPicker',
  'statusDotSize',
  'hemMarkerDiscSize',
  'pulseDotSize',
  'onlineStatusDotSize',
  'typingDotSize',
  'onboardingBulletSize',
  'ratingRowAvatarSize',
  'ratingEntryAvatarSize',
  'familyAvatarCompactSize',
  'messagingAvatarSize',
  'seasonalIllustrationSize',
  'splashClocheSize',
  'uploadStateCircleSize',
  'importStepDiscSize',
  'selectionIndicatorSize',
  'syncBandIconGap',
  // dialog, sheet, list or card size constraint
  'dialogMaxWidthMedium',
  'dialogMaxWidthLarge',
  'adminSignInMaxWidth',
  'voiceHeardChipMaxWidth',
  'messageAttachmentMaxWidth',
  'messagePollMaxWidth',
  'dialogMaxHeightSmall',
  'dialogMaxHeightMedium',
  'dialogMaxHeightLarge',
  'sheetMaxHeightFraction',
  'recipeGridMinTwoColumnWidth',
  'sheetRowMinHeight',
  'tallRowMinHeight',
  'heirloomTabletMaxHeight',
  'draftListMaxHeight',
  'draftDialogMinWidth',
  'addToListMaxHeight',
  'suggestionListMaxHeight',
  'shareTargetsMinHeight',
  'shareTargetsMaxHeight',
  'weekListGutterMinWidth',
  'chatImageMaxHeight',
  'pendingInviteesMaxHeight',
  'friendPickerMaxHeight',
  // drawn component geometry or single-use role measure
  'buttonHeight',
  'fabClearance',
  'dayCellPaddingH',
  'dayCellPaddingV',
  'minHeightLarge',
  'controlVisualHeight',
  'fieldVisualPaddingY',
  'underlineTabHeight',
  // Hem only, from the pictures Malin approved 2026-12-22 (HM-15, HM-17,
  // HM-22); tokens.json has no step for them.
  'radiusHemCard',
  'radiusHemField',
  'hemStartButtonHeight',
  'hemFieldHeight',
  'fieldTapPad',
  'feedbackFabBottomOffset',
  'feedbackFabSnackBarClearance',
  'borderWidthThick',
  'heightXLarge',
  'gridAspectRatio',
  'bottomNavStackGap',
  'bottomNavMarkerThickness',
  'sectionBandHeight',
  'formBlockGap',
  'compactStepperButton',
  'topBarSecondaryGap',
  'width12',
  'dividerHeight',
  'detailPaneListWidth',
  'dayColumnBaseWidth',
  'diffFieldNameWidth',
  'presenceNameColumnWidth',
  'markerCountGap',
];
final _allowed = _allowedList.toSet();
