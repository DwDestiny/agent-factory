/* Agent Factory — Cloudflare Web Analytics loader (classic script, zero build).
 * Cloudflare Web Analytics is cookie-less and needs no consent banner, but it is still
 * opt-in: nothing is sent until a beacon token is configured, and even then this file
 * stays silent on file://, local hosts, Do-Not-Track / Global Privacy Control, and inside
 * the demo-board iframes (the embedding page already counts the visit).
 * When it stays silent it makes no network request and writes nothing to the console.
 * Configuration, either one: window.AF_ANALYTICS_CF_TOKEN (set before this script runs)
 * or CF_BEACON_TOKEN below. Anything unreadable or malformed counts as "not configured".
 */
(function () {
  "use strict";

  var CF_BEACON_TOKEN = "";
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

  // Returns { token } when the beacon may load, otherwise { reason } why it stays silent.
  function decide(win, nav) {
    var token = normalizeToken(win.AF_ANALYTICS_CF_TOKEN) || normalizeToken(CF_BEACON_TOKEN);
    if (!token) return { reason: "no-token" };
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
    var script = doc.createElement("script");
    script.defer = true;
    script.src = BEACON_SRC;
    script.setAttribute("data-cf-beacon", '{"token":"' + token + '"}');
    (doc.head || doc.documentElement).appendChild(script);
  }

  try {
    var decision = decide(window, navigator);
    if (decision.token) load(window, decision.token);
  } catch (_) {
    // Environment unreadable: treat as not configured (no request, no console output).
  }
})();
