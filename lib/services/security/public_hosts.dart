import 'dart:io';

/// Judges web addresses: only hosts on the public internet, by name and by
/// what the name resolves to at the time of asking.
class PublicHosts {
  PublicHosts({Future<List<InternetAddress>> Function(String host)? dnsLookup})
    : _dnsLookup = dnsLookup ?? InternetAddress.lookup;

  final Future<List<InternetAddress>> Function(String host) _dnsLookup;

  /// Whether [uri] is a web page on a public host. A name that cannot be
  /// looked up is not.
  Future<bool> allows(Uri uri) async {
    if (!const {'http', 'https'}.contains(uri.scheme)) return false;
    final host = uri.host.toLowerCase();
    if (isBlocked(host)) return false;
    try {
      final addresses = await _dnsLookup(host);
      return addresses.isNotEmpty &&
          !addresses.any((a) => isBlocked(a.address));
    } catch (_) {
      return false;
    }
  }

  /// Returns true if the host should be blocked (private/internal addresses).
  static bool isBlocked(String host) {
    if (host.isEmpty) return true;

    final lower = host.toLowerCase();
    if (lower == 'localhost') return true;

    final addr = InternetAddress.tryParse(host);
    if (addr == null) return false; // Non-IP hostname, allow

    if (addr.type == InternetAddressType.IPv4) {
      final bytes = addr.rawAddress;
      if (bytes[0] == 127) return true; // 127.0.0.0/8
      if (bytes[0] == 10) return true; // 10.0.0.0/8
      if (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) {
        return true; // 172.16.0.0/12
      }
      if (bytes[0] == 192 && bytes[1] == 168) return true; // 192.168.0.0/16
      if (bytes[0] == 169 && bytes[1] == 254) return true; // 169.254.0.0/16
      if (bytes[0] == 0) return true; // 0.0.0.0
      return false;
    }

    if (addr.type == InternetAddressType.IPv6) {
      final bytes = addr.rawAddress;

      // IPv4-mapped IPv6 (::ffff:x.x.x.x) — check the embedded IPv4
      if (bytes.length == 16 &&
          bytes.sublist(0, 10).every((b) => b == 0) &&
          bytes[10] == 0xFF &&
          bytes[11] == 0xFF) {
        final ipv4Str = '${bytes[12]}.${bytes[13]}.${bytes[14]}.${bytes[15]}';
        return isBlocked(ipv4Str);
      }

      // ::1 loopback
      if (bytes.every((b) => b == 0) ||
          (bytes.sublist(0, 15).every((b) => b == 0) && bytes[15] == 1)) {
        return true;
      }
      // fc00::/7 unique local
      if ((bytes[0] & 0xFE) == 0xFC) return true;
      // fe80::/10 link-local
      if (bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80) return true;
      return false;
    }

    return false;
  }
}
