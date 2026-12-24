import 'package:butlery/services/import/post_text/social_site.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a post is on the site whose own domain or subdomain holds it', () {
    const posts = {
      'https://www.instagram.com/p/abc/': SocialSite.instagram,
      'https://instagr.am/p/abc': SocialSite.instagram,
      'https://vm.tiktok.com/ZM1/': SocialSite.tiktok,
      'TIKTOK.COM/@a/video/1': SocialSite.tiktok,
      ' https://m.facebook.com/story.php?id=1 ': SocialSite.facebook,
      'https://fb.com/x': SocialSite.facebook,
      'https://fb.watch/abc/': SocialSite.facebook,
    };
    for (final MapEntry(key: link, value: site) in posts.entries) {
      expect(SocialSite.of(link), site, reason: link);
    }
  });

  test('a lookalike address is no site', () {
    for (final link in [
      'https://nottiktok.com/@a/video/1',
      'https://facebook.com.evil.se/post',
      'https://evil.se/instagram.com/p/abc',
      'https://evil.se/?u=https://tiktok.com/1',
      'https://tiktok.com@evil.se/1',
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      'kolla https://tiktok.com/1',
      '',
      null,
    ]) {
      expect(SocialSite.of(link), isNull, reason: '$link');
    }
  });
}
