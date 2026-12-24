import 'package:butlery/services/import/fetchers/html_fetch.dart';
import 'package:butlery/services/import/pinterest_link.dart';
import 'package:flutter_test/flutter_test.dart';

const _source = 'https://www.example.se/recept/kanelbullar';

String _page(String metas) => '<html><head>$metas</head><body></body></html>';

String _meta(String content, {String key = 'property="og:see_also"'}) =>
    '<meta $key content="$content">';

void main() {
  group('PinterestLink.isPinterest', () {
    for (final link in const [
      'https://www.pinterest.com/pin/123/',
      'https://se.pinterest.com/pin/123/',
      'https://www.pinterest.se/pin/123/',
      'https://pinterest.co.uk/pin/123/',
      'https://www.pinterest.com.au/pin/123/',
      'https://pin.it/abc123',
      'pin.it/abc123',
      '  HTTPS://WWW.PINTEREST.COM/pin/123/  ',
    ]) {
      test('takes "$link" for a pin link', () {
        expect(PinterestLink.isPinterest(link), isTrue);
      });
    }

    for (final other in const [
      'https://notpinterest.com/pin/123/',
      'https://pinterest.com.evil.com/pin/123/',
      'https://pin.it.evil.com/abc',
      'https://spin.it/abc',
      'https://evil.com/pin.it/abc',
      'https://evil.com/?u=https://pinterest.com/pin/1',
      'https://pinterest.com@evil.com/pin/1',
      'https://www.example.se/recept',
      'Kolla https://pin.it/abc123',
      '',
    ]) {
      test('does not take "$other" for a pin link', () {
        expect(PinterestLink.isPinterest(other), isFalse);
      });
    }
  });

  group('PinterestLink.sourceIn', () {
    test('reads the source from og:see_also', () {
      expect(PinterestLink.sourceIn(_page(_meta(_source))), _source);
    });

    test('reads the source from pinterestapp:source given by name', () {
      final html = _page(_meta(_source, key: 'name="pinterestapp:source"'));

      expect(PinterestLink.sourceIn(html), _source);
    });

    test('skips unusable tags and takes the next usable one', () {
      final html = _page(
        '<meta property="og:see_also">'
        '${_meta('javascript:alert(1)')}'
        '${_meta('/pin/456/')}'
        '${_meta('https://www.pinterest.se/pin/456/')}'
        '${_meta(_source)}',
      );

      expect(PinterestLink.sourceIn(html), _source);
    });

    test('names no source when only the picture and Pinterest are linked', () {
      final html = _page(
        '${_meta('https://i.example.com/bild.jpg', key: 'property="og:image"')}'
        '${_meta('https://pin.it/abc123')}',
      );

      expect(PinterestLink.sourceIn(html), isNull);
    });
  });

  group('PinterestLink.follow', () {
    late List<String> fetched;

    setUp(() => fetched = []);

    Future<String> follow(String input, HtmlFetch answer) =>
        PinterestLink.follow(input, (url) async {
          fetched.add(url);
          return answer;
        });

    test('answers with the source page of a pin', () async {
      final result = await follow(
        'https://www.pinterest.se/pin/123/',
        HtmlFetch.ok(_page(_meta(_source))),
      );

      expect(result, _source);
      expect(fetched, ['https://www.pinterest.se/pin/123/']);
    });

    test('asks for a pasted pin.it link with https in front', () async {
      final result = await follow(
        ' pin.it/abc123 ',
        HtmlFetch.ok(_page(_meta(_source))),
      );

      expect(result, _source);
      expect(fetched, ['https://pin.it/abc123']);
    });

    test('leaves a link that is not a pin unfetched and unchanged', () async {
      const link = 'https://notpinterest.com/pin/123/';

      final result = await follow(link, HtmlFetch.ok(_page(_meta(_source))));

      expect(result, link);
      expect(fetched, isEmpty);
    });

    for (final (why, answer) in [
      ('its page names no source', HtmlFetch.ok(_page(''))),
      ('its page is refused', const HtmlFetch.status(403)),
      ('its page cannot be reached', const HtmlFetch.unreached()),
    ]) {
      test('keeps the pin link as typed when $why', () async {
        final result = await follow('pin.it/abc123', answer);

        expect(result, 'pin.it/abc123');
        expect(fetched, hasLength(1));
      });
    }
  });

  test('keeps the pin link when its page is too large to read', () async {
    final result = await PinterestLink.follow(
      'pin.it/abc123',
      (_) async => throw const HttpFetchException('too large'),
    );

    expect(result, 'pin.it/abc123');
  });
}
