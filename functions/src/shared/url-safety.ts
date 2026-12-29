/**
 * URL safety validation for SSRF prevention.
 *
 * Rejects private IPv4/IPv6 ranges, IPv4-mapped IPv6 addresses, cloud metadata
 * hosts, localhost, and non-HTTPS protocols.
 * Used by LLM functions (image URLs) and notification service (imageUrl).
 */

/**
 * Returns true if the four IPv4 octets fall in any non-public range
 * (unspecified, loopback, RFC 1918, CGNAT, link-local/metadata, multicast, reserved).
 */
function isPrivateIpv4(a: number, b: number, _c: number, _d: number): boolean {
  if (a === 0) return true; // 0.0.0.0/8 ("this network")
  if (a === 10) return true; // 10.0.0.0/8 (RFC 1918)
  if (a === 100 && b >= 64 && b <= 127) return true; // 100.64.0.0/10 (CGNAT)
  if (a === 127) return true; // 127.0.0.0/8 (loopback)
  if (a === 169 && b === 254) return true; // 169.254.0.0/16 (link-local / cloud metadata)
  if (a === 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12 (RFC 1918)
  if (a === 192 && b === 168) return true; // 192.168.0.0/16 (RFC 1918)
  if (a >= 224) return true; // 224.0.0.0/4 multicast + 240.0.0.0/4 reserved
  return false;
}

/**
 * Parse an IPv4 dotted-decimal string into four 0..255 octets, or null.
 */
function parseIpv4(host: string): [number, number, number, number] | null {
  const parts = host.split(".");
  if (parts.length !== 4 || !parts.every((p) => /^\d+$/.test(p))) {
    return null;
  }
  const octets = parts.map((p) => parseInt(p, 10));
  if (octets.some((o) => o < 0 || o > 255)) return null;
  return [octets[0], octets[1], octets[2], octets[3]];
}

/**
 * Parse an IPv6 literal (without surrounding brackets) into eight 16-bit groups.
 * Handles `::` zero compression and embedded trailing dotted-decimal IPv4.
 * Returns null on malformed input so callers can fail closed.
 */
function parseIpv6(raw: string): number[] | null {
  // Strip any zone identifier if present.
  const withoutZone = raw.split("%")[0];
  let addr = withoutZone;

  // Convert embedded dotted-decimal IPv4 suffix (e.g. `::ffff:169.254.169.254`)
  // into two hex groups in case an input was not pre-canonicalized to hex.
  const lastColon = addr.lastIndexOf(":");
  if (lastColon !== -1 && addr.slice(lastColon + 1).includes(".")) {
    const ipv4 = parseIpv4(addr.slice(lastColon + 1));
    if (!ipv4) return null;
    const hi = ((ipv4[0] << 8) | ipv4[1]).toString(16);
    const lo = ((ipv4[2] << 8) | ipv4[3]).toString(16);
    addr = `${addr.slice(0, lastColon + 1)}${hi}:${lo}`;
  }

  const halves = addr.split("::");
  if (halves.length > 2) return null;

  const parseSide = (side: string): number[] | null => {
    if (side === "") return [];
    const tokens = side.split(":");
    const out: number[] = [];
    for (const token of tokens) {
      if (!/^[0-9a-f]{1,4}$/.test(token)) return null;
      out.push(parseInt(token, 16));
    }
    return out;
  };

  if (halves.length === 1) {
    const groups = parseSide(halves[0]);
    return groups && groups.length === 8 ? groups : null;
  }

  const left = parseSide(halves[0]);
  const right = parseSide(halves[1]);
  if (!left || !right) return null;
  const missing = 8 - (left.length + right.length);
  if (missing < 1) return null;
  return [...left, ...new Array<number>(missing).fill(0), ...right];
}

/**
 * Returns true if the eight IPv6 16-bit groups denote a non-public address
 * (unspecified, loopback, ULA, link-local, site-local, multicast, or an
 * IPv4-mapped / IPv4-compatible / NAT64 address wrapping a private IPv4).
 */
function isPrivateIpv6(g: number[]): boolean {
  const allZeroPrefix6 =
    g[0] === 0 && g[1] === 0 && g[2] === 0 && g[3] === 0 && g[4] === 0 && g[5] === 0;

  // Unspecified `::` and loopback `::1`.
  if (allZeroPrefix6 && g[6] === 0 && (g[7] === 0 || g[7] === 1)) {
    return true;
  }

  // IPv4-mapped IPv6 `::ffff:0:0/96` (Node URL canonicalizes dotted IPv4 into hex groups)
  // and RFC 2765 IPv4-translated `::ffff:0:0:0/96`.
  const isIpv4Mapped =
    g[0] === 0 && g[1] === 0 && g[2] === 0 && g[3] === 0 && g[4] === 0 && g[5] === 0xffff;
  const isIpv4Translated =
    g[0] === 0 && g[1] === 0 && g[2] === 0 && g[3] === 0 && g[4] === 0xffff && g[5] === 0;
  if (isIpv4Mapped || isIpv4Translated) {
    return isPrivateIpv4((g[6] >> 8) & 0xff, g[6] & 0xff, (g[7] >> 8) & 0xff, g[7] & 0xff);
  }

  // RFC 8215 local-use NAT64 `64:ff9b:1::/48` is reserved for private translation.
  if (g[0] === 0x0064 && g[1] === 0xff9b && g[2] === 0x0001) {
    return true;
  }

  // Deprecated IPv4-compatible `::/96` and RFC 6052 well-known NAT64 `64:ff9b::/96`.
  const isNat64 =
    g[0] === 0x0064 && g[1] === 0xff9b && g[2] === 0 && g[3] === 0 && g[4] === 0 && g[5] === 0;
  if (allZeroPrefix6 || isNat64) {
    return isPrivateIpv4((g[6] >> 8) & 0xff, g[6] & 0xff, (g[7] >> 8) & 0xff, g[7] & 0xff);
  }

  // Unique Local Addresses (ULA): fc00::/7 (`fc00`..`fdff`).
  if ((g[0] & 0xfe00) === 0xfc00) return true;

  // Link-local unicast: fe80::/10 (`fe80`..`febf`).
  if ((g[0] & 0xffc0) === 0xfe80) return true;

  // Deprecated site-local: fec0::/10 (`fec0`..`feff`).
  if ((g[0] & 0xffc0) === 0xfec0) return true;

  // Multicast: ff00::/8.
  if ((g[0] & 0xff00) === 0xff00) return true;

  return false;
}

/**
 * Validate that a URL is safe to pass to an external service.
 * Rejects private IPs, localhost, internal metadata hosts, and non-HTTPS protocols.
 */
export function isAllowedUrl(url: string): boolean {
  try {
    const parsed = new URL(url);

    // Only allow HTTPS.
    if (parsed.protocol !== "https:") return false;

    // Strip trailing dots so FQDN spellings like `localhost.` or
    // `metadata.google.internal.` cannot bypass hostname checks.
    const rawHost = parsed.hostname.toLowerCase().replace(/\.+$/, "");
    if (!rawHost) return false;

    // WHATWG URL retains `[...]` brackets around IPv6 literals.
    const isBracketedIpv6 = rawHost.startsWith("[") && rawHost.endsWith("]");
    const hostname = isBracketedIpv6 ? rawHost.slice(1, -1) : rawHost;

    // Block localhost and internal / cloud metadata hostnames.
    if (
      hostname === "localhost" ||
      hostname.endsWith(".localhost") ||
      hostname === "metadata" ||
      hostname === "metadata.goog" ||
      hostname.endsWith(".metadata.goog") ||
      hostname === "metadata.google.internal" ||
      hostname.endsWith(".internal")
    ) {
      return false;
    }

    // Check IPv6 literals (fail closed if malformed).
    if (isBracketedIpv6 || hostname.includes(":")) {
      const groups = parseIpv6(hostname);
      if (!groups) return false;
      if (isPrivateIpv6(groups)) return false;
      return true;
    }

    // Check IPv4 literals.
    const ipv4 = parseIpv4(hostname);
    if (ipv4 && isPrivateIpv4(ipv4[0], ipv4[1], ipv4[2], ipv4[3])) {
      return false;
    }

    return true;
  } catch {
    return false;
  }
}
