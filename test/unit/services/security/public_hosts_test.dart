import 'dart:io';

import 'package:butlery/services/security/public_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final page = Uri.parse('https://recept.se/paj');

  Future<bool> allows(List<String> addresses, {Uri? uri}) => PublicHosts(
    dnsLookup: (_) async => [for (final a in addresses) InternetAddress(a)],
  ).allows(uri ?? page);

  test('a name that resolves to public addresses only is allowed', () async {
    expect(await allows(['93.184.216.34', '93.184.216.35']), isTrue);
  });

  test('one private address among public ones refuses the name', () async {
    expect(await allows(['93.184.216.34', '192.168.1.1']), isFalse);
  });

  test('a name without addresses is refused', () async {
    expect(await allows([]), isFalse);
  });

  test('a name that cannot be looked up is refused', () async {
    final hosts = PublicHosts(
      dnsLookup: (_) async => throw const SocketException('no network'),
    );

    expect(await hosts.allows(page), isFalse);
  });

  test('only web pages are allowed', () async {
    expect(
      await allows(['93.184.216.34'], uri: Uri.parse('ftp://recept.se/paj')),
      isFalse,
    );
  });
}
