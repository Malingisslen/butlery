/// Which web pages may be shown inside the app when a recipe is compared with
/// its original.
///
/// The address can come from a recipe someone else shared, so it is never
/// trusted: only encrypted pages on ordinary public sites are let in.
class OriginalPagePolicy {
  const OriginalPagePolicy._();

  /// Sites that show a post only to those signed in, or whose terms want the
  /// post shown in their own app.
  static const _ownAppSites = [
    'tiktok.com',
    'instagram.com',
    'facebook.com',
    'fb.com',
    'fb.watch',
    'threads.net',
    'threads.com',
    'pin.it',
    'youtube.com',
    'youtube-nocookie.com',
    'youtu.be',
  ];

  /// Names a home router or office network answers to.
  static const _privateEndings = {
    'local',
    'localhost',
    'internal',
    'intranet',
    'lan',
    'home',
    'corp',
    'arpa',
    'test',
    'invalid',
  };

  static final _publicEnding = RegExp(r'^([a-z]{2,}|xn--[a-z0-9-]+)$');

  /// [address] as it may be opened in the app, `http` turned into `https`, or
  /// null when it may not be.
  static Uri? pageFor(String? address) {
    if (address == null) return null;
    final uri = Uri.tryParse(address.trim());
    if (uri == null) return null;
    final secure = uri.scheme == 'http' && (!uri.hasPort || uri.port == 80)
        ? uri.replace(scheme: 'https', port: 443)
        : uri;
    return mayShow(secure) ? secure : null;
  }

  static bool mayShow(Uri uri) {
    if (uri.scheme != 'https' || uri.port != 443) return false;
    // "https://ica.se@evil.com" opens evil.com.
    if (uri.userInfo.isNotEmpty) return false;
    final host = uri.host.toLowerCase();
    final labels = host.split('.');
    // An address made of numbers, or of one word, is a machine on a network.
    if (labels.length < 2 || labels.any((l) => l.isEmpty)) return false;
    if (!_publicEnding.hasMatch(labels.last)) return false;
    if (_privateEndings.contains(labels.last)) return false;
    return !opensInOwnApp(host);
  }

  static bool opensInOwnApp(String host) {
    final name = host.toLowerCase();
    return _ownAppSites.any((s) => name == s || name.endsWith('.$s')) ||
        RegExp(r'(^|\.)pinterest\.[a-z.]+$').hasMatch(name);
  }
}

/// What the browser is to do with a step the page wants to take.
sealed class PageStep {
  const PageStep();
}

class PageStepAllowed extends PageStep {
  const PageStepAllowed();
}

class PageStepRefused extends PageStep {
  const PageStepRefused();
}

/// Refused as asked, and [uri] opened by the app in its place.
class PageStepReplaced extends PageStep {
  const PageStepReplaced(this.uri);
  final Uri uri;
}

/// Judges every step of one opened page.
class OriginalPageSteps {
  final _madeSecure = <String>{};

  /// The reader went back, and may follow the same link again.
  void steppedBack() => _madeSecure.clear();

  PageStep judge(
    Uri? uri, {
    required bool mainFrame,
    required bool tappedOnIphone,
  }) {
    if (uri == null) return const PageStepRefused();
    // iOS reports a tapped link to a new window as no main frame either.
    if (!mainFrame && !tappedOnIphone) {
      return const {'https', 'about', 'data', 'blob'}.contains(uri.scheme)
          ? const PageStepAllowed()
          : const PageStepRefused();
    }
    if (uri.scheme == 'http') {
      final secure = OriginalPagePolicy.pageFor(uri.toString());
      // A site that sends its own https page back to http would go round for
      // ever.
      return secure != null && _madeSecure.add(uri.toString())
          ? PageStepReplaced(secure)
          : const PageStepRefused();
    }
    if (!OriginalPagePolicy.mayShow(uri)) return const PageStepRefused();
    // iOS hands an allowed tap to the site's own app when there is one; a page
    // the app opens itself stays here.
    return tappedOnIphone ? PageStepReplaced(uri) : const PageStepAllowed();
  }
}
