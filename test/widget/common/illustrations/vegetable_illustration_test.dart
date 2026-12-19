/// Widget tests for VegetableIllustration.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/illustrations/vegetable_illustration.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('VegetableIllustration.getAssetPath', () {
    test('returns the correct asset path for every VegetableType', () {
      // The contract: every enum value has a non-null .webp path.
      for (final t in VegetableType.values) {
        final p = VegetableIllustration.getAssetPath(t);
        expect(p, startsWith('assets/illustrations/'));
        expect(p, endsWith('.webp'));
      }
    });

    test('paths are distinct per type', () {
      final paths = VegetableType.values
          .map(VegetableIllustration.getAssetPath)
          .toSet();
      expect(paths.length, VegetableType.values.length);
    });
  });

  group('VegetableIllustration — widget render', () {
    testWidgets('renders an Image.asset wrapped in Opacity', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const VegetableIllustration(
            type: VegetableType.broccoli,
          ),
        ),
      );
      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(Opacity), findsOneWidget);
    });

    testWidgets('size prop sets width and height on the Image', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const VegetableIllustration(
            type: VegetableType.carrot,
            size: 222,
          ),
        ),
      );
      final img = tester.widget<Image>(find.byType(Image));
      expect(img.width, 222);
      expect(img.height, 222);
    });

    testWidgets('opacity prop sets the Opacity child', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const VegetableIllustration(
            type: VegetableType.peaPod,
            opacity: 0.5,
          ),
        ),
      );
      final op = tester.widget<Opacity>(find.byType(Opacity));
      expect(op.opacity, 0.5);
    });

    // SKIP: errorBuilder mapping. Image.asset's errorBuilder fires
    // asynchronously via AssetBundle plumbing that doesn't resolve under the
    // widget-test harness without real asset binary; covering the private
    // `_getFallbackIcon`/`_getFallbackColor` helpers would require exposing
    // them as a test seam. Out of scope for this batch.
  });
}
