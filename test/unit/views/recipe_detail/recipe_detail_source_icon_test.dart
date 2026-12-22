import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/widgets/recipe/recipe_source_card.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// BUT-1041: the recipe-detail source link picks a platform-aware leading icon
/// purely by sniffing the URL host — no sourceType enum / schema migration.
/// These tests pin that host→icon contract so the affordance keeps reading as
/// "media" for video imports and "external link" for everything else.
void main() {
  group('RecipeSourceCard.sourceIcon', () {
    test('YouTube watch URLs map to the play icon', () {
      expect(
        RecipeSourceCard.sourceIcon(
          'https://www.youtube.com/watch?v=abc123',
        ),
        ButleryIcons.video,
      );
    });

    test('youtu.be short links map to the play icon', () {
      expect(
        RecipeSourceCard.sourceIcon('https://youtu.be/abc123'),
        ButleryIcons.video,
      );
    });

    test('YouTube subdomains (m.youtube.com) still map to the play icon', () {
      expect(
        RecipeSourceCard.sourceIcon('https://m.youtube.com/watch?v=x'),
        ButleryIcons.video,
      );
    });

    test('TikTok URLs map to the music icon', () {
      expect(
        RecipeSourceCard.sourceIcon(
          'https://www.tiktok.com/@chef/video/123',
        ),
        ButleryIcons.video,
      );
    });

    test('TikTok share subdomains (vm.tiktok.com) map to the music icon', () {
      expect(
        RecipeSourceCard.sourceIcon('https://vm.tiktok.com/ABCDEF/'),
        ButleryIcons.video,
      );
    });

    test('generic web recipe sources map to the external-link icon', () {
      expect(
        RecipeSourceCard.sourceIcon('https://www.ica.se/recept/xyz'),
        ButleryIcons.externalLink,
      );
    });

    test('hostless input (no parseable host) falls back to external-link', () {
      // 'not a url' parses to a relative ref with an empty host → fallback.
      expect(
        RecipeSourceCard.sourceIcon('not a url'),
        ButleryIcons.externalLink,
      );
    });

    test('mixed-case host input still maps correctly', () {
      // Uri.host already RFC-normalizes case; the .toLowerCase() in sourceIcon
      // is dead-defensive. This pins the user-visible result regardless.
      expect(
        RecipeSourceCard.sourceIcon('https://YouTube.com/watch?v=x'),
        ButleryIcons.video,
      );
    });
  });
}
