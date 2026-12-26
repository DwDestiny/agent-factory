/* Agent Factory — Cloudflare Web Analytics loader (classic script, zero build).
 * Cloudflare Web Analytics is cookie-less and needs no consent banner. A public
 * Cloudflare Web Analytics beacon (CF_PUBLIC_BEACON) is built in; it is enabled by
 * default only on the official site host dwdestiny.github.io. This file stays silent
 * (zero requests, zero console output) on file://, local hosts, Do-Not-Track / Global
 * Privacy Control, inside iframes marked data-skip-iframe="1" (the embedding page
 * already counts the visit), and on fork/preview domains without their own token.
 * Configuration: window.AF_ANALYTICS_CF_TOKEN (set before this script runs) overrides
 * the built-in beacon; set it to "" / false / null / "off" / any non-32-digit-hex
 * value to disable analytics completely (no fallback to CF_PUBLIC_BEACON).
 * Anything unreadable or malformed counts as "not configured".
 */
(function () {
  "use strict";

  var CF_PUBLIC_BEACON = "261d725da7664881823f14dcff114f91";
  var BEACON_SRC = "https://static.cloudflareinsights.com/beacon.min.js";

  // Only a bare 32-digit hex string is accepted; quotes, braces or other padding are not.
  function normalizeToken(value) {
    if (typeof value !== "string") return "";
    var token = value.trim();
    return /^[0-9a-f]{32}$/i.test(token) ? token.toLowerCase() : "";
  }

  function isLocalHost(hostname) {
    var host = String(hostname || "").toLowerCase().replace(/\.$/, "");
    return host === "localhost" || host.slice(-10) === ".localhost" ||
      host === "127.0.0.1" || host === "[::1]";
  }

  var OFFICIAL_HOST = "dwdestiny.github.io";

  // Returns { token } when the beacon may load, otherwise { reason } why it stays silent.
  function decide(win, nav) {
    var token;
    if (win.AF_ANALYTICS_CF_TOKEN !== undefined) {
      token = normalizeToken(win.AF_ANALYTICS_CF_TOKEN);
      if (!token) return { reason: "override-disabled" };
    } else {
      if (String(win.location.hostname || "").toLowerCase().replace(/\.$/, "") !== OFFICIAL_HOST) {
        return { reason: "foreign-host" };
      }
      token = normalizeToken(CF_PUBLIC_BEACON);
      if (!token) return { reason: "no-token" };
    }
    var loc = win.location;
    if (loc.protocol !== "https:" && loc.protocol !== "http:") return { reason: "protocol" };
    if (isLocalHost(loc.hostname)) return { reason: "local-host" };
    if (nav.doNotTrack === "1" || win.doNotTrack === "1" || nav.globalPrivacyControl === true) {
      return { reason: "do-not-track" };
    }
    var self = win.document.currentScript;
    if (self && self.getAttribute("data-skip-iframe") === "1" && win.self !== win.top) {
      return { reason: "iframe" };
    }
    return { token: token };
  }

  function load(win, token) {
    var doc = win.document;
    if (win.__afCfBeaconLoaded) return;
    if (doc.querySelector && doc.querySelector('script[data-cf-beacon]')) return;
    var script = doc.createElement("script");
    script.defer = true;
    script.src = BEACON_SRC;
    script.setAttribute("data-cf-beacon", '{"token":"' + token + '"}');
    (doc.head || doc.documentElement).appendChild(script);
    win.__afCfBeaconLoaded = true;
  }

  try {
    var decision = decide(window, navigator);
    if (decision.token) load(window, decision.token);
  } catch (_) {
    // Environment unreadable: treat as not configured (no request, no console output).
  }
})();
