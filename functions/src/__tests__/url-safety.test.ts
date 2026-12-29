/**
 * BUT-2800: SSRF URL safety unit tests.
 *
 * Covers IPv6 bracket stripping, IPv6 loopback/unspecified/ULA/link-local,
 * IPv4-mapped IPv6 (`::ffff:...` including GCP metadata `169.254.169.254`),
 * IPv4 loopback/RFC 1918/CGNAT/link-local, and `.internal` metadata hosts.
 *
 * Run with: npx ts-node src/__tests__/url-safety.test.ts
 */

import { isAllowedUrl } from "../shared/url-safety";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const BLOCKED_URLS: Array<[string, string]> = [
  // Non-HTTPS protocols
  ["http scheme", "http://example.com/image.jpg"],
  ["file scheme", "file:///etc/passwd"],
  ["javascript scheme", "javascript:alert(1)"],

  // Localhost and internal metadata hostnames
  ["localhost", "https://localhost/secret"],
  ["localhost trailing dot", "https://localhost./secret"],
  ["subdomain of localhost", "https://foo.localhost/secret"],
  ["GCP metadata host", "https://metadata.google.internal/computeMetadata/v1/"],
  ["GCP metadata trailing dot", "https://metadata.google.internal./computeMetadata/v1/"],
  ["GCP metadata.goog alias", "https://metadata.goog/computeMetadata/v1/"],
  ["GCP metadata.goog trailing dot", "https://metadata.goog./computeMetadata/v1/"],
  ["generic .internal host", "https://service.corp.internal/api"],
  ["short metadata host", "https://metadata/computeMetadata/v1/"],

  // IPv4 private, loopback, CGNAT, link-local, metadata
  ["IPv4 0.0.0.0", "https://0.0.0.0/a"],
  ["IPv4 127.0.0.1", "https://127.0.0.1/a"],
  ["IPv4 127.0.0.2 loopback range", "https://127.0.0.2/a"],
  ["IPv4 hex loopback", "https://0x7f000001/a"],
  ["IPv4 decimal loopback", "https://2130706433/a"],
  ["IPv4 10.0.0.1", "https://10.0.0.1/a"],
  ["IPv4 172.16.0.1", "https://172.16.0.1/a"],
  ["IPv4 172.31.255.254", "https://172.31.255.254/a"],
  ["IPv4 192.168.1.1", "https://192.168.1.1/a"],
  ["IPv4 169.254.169.254 metadata", "https://169.254.169.254/latest/meta-data/"],
  ["IPv4 CGNAT 100.64.0.1", "https://100.64.0.1/a"],
  ["IPv4 CGNAT 100.127.255.254", "https://100.127.255.254/a"],
  ["IPv4 multicast 224.0.0.1", "https://224.0.0.1/a"],

  // IPv6 loopback, unspecified, link-local, ULA, multicast
  ["IPv6 loopback ::1", "https://[::1]/a"],
  ["IPv6 expanded loopback", "https://[0:0:0:0:0:0:0:1]/a"],
  ["IPv6 unspecified ::", "https://[::]/a"],
  ["IPv6 expanded unspecified", "https://[0:0:0:0:0:0:0:0]/a"],
  ["IPv6 link-local fe80::1", "https://[fe80::1]/a"],
  ["IPv6 link-local upper edge febf::1", "https://[febf::1]/a"],
  ["IPv6 ULA fc00::1", "https://[fc00::1]/a"],
  ["IPv6 ULA fd12:3456::1", "https://[fd12:3456::1]/a"],
  ["IPv6 site-local fec0::1", "https://[fec0::1]/a"],
  ["IPv6 multicast ff02::1", "https://[ff02::1]/a"],

  // IPv4-mapped IPv6 (WHATWG URL canonicalizes these to hex groups)
  ["IPv4-mapped IPv6 metadata", "https://[::ffff:169.254.169.254]/latest/meta-data/"],
  ["IPv4-mapped IPv6 metadata hex", "https://[::ffff:a9fe:a9fe]/latest/meta-data/"],
  ["IPv4-mapped IPv6 loopback", "https://[::ffff:127.0.0.1]/a"],
  ["IPv4-mapped IPv6 127.0.0.2", "https://[::ffff:127.0.0.2]/a"],
  ["IPv4-mapped IPv6 RFC 1918 10/8", "https://[::ffff:10.0.0.1]/a"],
  ["IPv4-mapped IPv6 RFC 1918 172.16/12", "https://[::ffff:172.16.0.1]/a"],
  ["IPv4-mapped IPv6 RFC 1918 192.168/16", "https://[::ffff:192.168.1.1]/a"],
  ["IPv4-mapped IPv6 CGNAT 100.64/10", "https://[::ffff:100.64.0.1]/a"],
  ["IPv4-mapped IPv6 0.0.0.0", "https://[::ffff:0.0.0.0]/a"],
  ["IPv4-mapped IPv6 expanded prefix", "https://[0:0:0:0:0:ffff:7f00:1]/a"],

  // IPv4-compatible, IPv4-translated (RFC 2765), and NAT64 (RFC 6052 / RFC 8215)
  ["IPv4-compatible metadata", "https://[::169.254.169.254]/a"],
  ["IPv4-translated metadata", "https://[::ffff:0:169.254.169.254]/a"],
  ["IPv4-translated loopback", "https://[::ffff:0:127.0.0.1]/a"],
  ["IPv4-translated RFC 1918", "https://[::ffff:0:10.0.0.1]/a"],
  ["NAT64 metadata", "https://[64:ff9b::169.254.169.254]/a"],
  ["RFC 8215 local NAT64", "https://[64:ff9b:1::1]/a"],
  ["RFC 8215 local NAT64 metadata", "https://[64:ff9b:1::169.254.169.254]/a"],

  // Invalid URLs
  ["empty string", ""],
  ["malformed URL", "not-a-url"],
];

const ALLOWED_URLS: Array<[string, string]> = [
  ["public HTTPS domain", "https://firebasestorage.googleapis.com/v0/b/butlery/o/pic.jpg"],
  ["public HTTPS host with port", "https://cdn.example.com:8443/photo.png"],
  ["public IPv4", "https://93.184.216.34/image.jpg"],
  ["IPv4 just outside CGNAT low", "https://100.63.255.255/image.jpg"],
  ["IPv4 just outside CGNAT high", "https://100.128.0.1/image.jpg"],
  ["IPv4 just outside 172.16/12", "https://172.32.0.1/image.jpg"],
  ["public IPv6", "https://[2606:4700:4700::1111]/image.jpg"],
  ["IPv4-mapped public IPv6", "https://[::ffff:93.184.216.34]/image.jpg"],
  ["IPv4-translated public IPv6", "https://[::ffff:0:93.184.216.34]/image.jpg"],
  ["domain containing internal as substring", "https://internal-recipes.example.com/a.jpg"],
];

const cases: UnitCase[] = [
  ...BLOCKED_URLS.map(([label, url]) => ({
    name: `blocks ${label}`,
    fn: () => {
      assertEqual(isAllowedUrl(url), false, `expected blocked: ${url}`);
    },
  })),
  ...ALLOWED_URLS.map(([label, url]) => ({
    name: `allows ${label}`,
    fn: () => {
      assertEqual(isAllowedUrl(url), true, `expected allowed: ${url}`);
    },
  })),
];

void runTests("BUT-2800: SSRF URL safety", cases);
