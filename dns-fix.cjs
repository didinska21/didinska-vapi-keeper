// Preload for Node on VPSes with a flaky local resolver.
// The vapi CLI does its own DNS lookups and treats a transient lookup
// failure as fatal — including during the agent-link polling window,
// which discards an already-approved link. Point Node's resolver at
// public DNS directly and prefer IPv4 (many VPSes have no IPv6 route).
try {
  const dns = require('node:dns');
  dns.setServers(['1.1.1.1', '8.8.8.8', '1.0.0.1']);
  if (typeof dns.setDefaultResultOrder === 'function') {
    dns.setDefaultResultOrder('ipv4first');
  }
} catch (_) {
  /* never break the CLI because of the fix itself */
}
