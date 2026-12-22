// lib/widgets/import/youtube_logo_link.dart
//
// YouTube's own logo, as a link to the video the content came from.
//
// The two files in assets/brand are YouTube's, unmodified, from
// https://brand.youtube/youtube-logo/. Their branding rules
// (https://developers.google.com/youtube/terms/branding-guidelines): the logo
// links to YouTube content, is at least 20 px high, keeps a clear space the
// size of its triangle, sits on one solid colour and is never the page's most
// prominent element.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/press_fill.dart';

class YouTubeLogoLink extends StatelessWidget {
  const YouTubeLogoLink({required this.videoUrl, super.key});

  final String videoUrl;

  static const onLight =
      'assets/brand/yt_logo_fullcolor_almostblack_digital.png';
  static const onDark = 'assets/brand/yt_logo_fullcolor_white_digital.png';

  /// The file carries its own clear space, so the logo inside it is half this
  /// high: 24 px.
  static const double height = AppDimensions.minTouchTarget;

  static const _fileWidth = 1705;
  static const _fileHeight = 573;
  static const double width = height * _fileWidth / _fileHeight;

  /// Opens the video in the YouTube app, or in the browser without one.
  static Future<void> open(BuildContext context, String videoUrl) async {
    final uri = Uri.tryParse(videoUrl);
    if (uri != null && await openExternalLink(uri)) return;
    if (!context.mounted) return;
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.errorCouldNotOpenLink,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: context.l10n.a11yOpenVideoOnYoutube,
      link: true,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            onTap: () => open(context, videoUrl),
            borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            child: Image.asset(
              dark ? onDark : onLight,
              width: width,
              height: height,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    );
  }
}
