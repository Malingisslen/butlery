/// YouTube's logo is shown as YouTube publishes it: the file unmodified, large
/// enough, the right one for the background, and a link to the video.
/// https://developers.google.com/youtube/terms/branding-guidelines
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/import/youtube_logo_link.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

const _video = 'https://youtu.be/dQw4w9WgXcQ';

// From YouTube's own archive, linked on https://brand.youtube/youtube-logo/.
const _published = {
  YouTubeLogoLink.onLight:
      '9d9674fdc18083dad15563ef34773ec5337db21aa4ce75c45977a894784d728f',
  YouTubeLogoLink.onDark:
      '1bc961a4149125ae68018ca083f25abf254bd689606c1aac9354eff750384ac1',
};

void main() {
  test('the two files are the ones YouTube publishes', () {
    for (final MapEntry(key: path, value: hash) in _published.entries) {
      expect(
        sha256.convert(File(path).readAsBytesSync()).toString(),
        hash,
        reason: path,
      );
    }
  });

  // YouTube asks for at least 20 px, and for clear space around the logo. The
  // file carries the clear space, so the logo is measured inside it.
  test('the logo itself is at least 20 px high', () async {
    final codec = await ui.instantiateImageCodec(
      File(YouTubeLogoLink.onLight).readAsBytesSync(),
    );
    final image = (await codec.getNextFrame()).image;
    final pixels = (await image.toByteData())!;
    var top = image.height;
    var bottom = 0;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        if (pixels.getUint8((y * image.width + x) * 4 + 3) > 128) {
          if (y < top) top = y;
          bottom = y;
          break;
        }
      }
    }
    final shown = (bottom - top + 1) * YouTubeLogoLink.height / image.height;

    expect(shown, greaterThanOrEqualTo(20));
    expect(
      YouTubeLogoLink.width / YouTubeLogoLink.height,
      closeTo(image.width / image.height, 0.001),
      reason: 'drawn in its own proportions',
    );
  });

  testWidgets('each theme gets its own file, as one link', (tester) async {
    final handle = tester.ensureSemantics();
    for (final (theme, file) in [
      (AppTheme.lightTheme, YouTubeLogoLink.onLight),
      (AppTheme.darkTheme, YouTubeLogoLink.onDark),
    ]) {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Theme(
            data: theme,
            child: const Center(child: YouTubeLogoLink(videoUrl: _video)),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image)).image;
      expect((image as AssetImage).assetName, file);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Öppna videon på YouTube')),
        isSemantics(isLink: true, hasTapAction: true),
      );
      expect(
        tester.getSize(find.byType(YouTubeLogoLink)).height,
        greaterThanOrEqualTo(48),
      );
    }
    handle.dispose();
  });
}
