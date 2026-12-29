/// Script run by the in-app JS API self-test.
///
/// Each entry is an API the extension engine is expected to expose. The
/// result is a JSON object of name to "function", "object", or "missing".
const jsApiSelfTestScript = r'''
(function () {
  function kind(value) {
    if (value === undefined || value === null) return "missing";
    return typeof value;
  }
  return JSON.stringify({
    setTimeout: kind(typeof setTimeout === "function" ? setTimeout : undefined),
    clearTimeout: kind(typeof clearTimeout === "function" ? clearTimeout : undefined),
    setInterval: kind(typeof setInterval === "function" ? setInterval : undefined),
    clearInterval: kind(typeof clearInterval === "function" ? clearInterval : undefined),
    URL: kind(typeof URL === "function" ? URL : undefined),
    URLSearchParams: kind(typeof URLSearchParams === "function" ? URLSearchParams : undefined),
    btoa: kind(typeof btoa === "function" ? btoa : undefined),
    atob: kind(typeof atob === "function" ? atob : undefined),
    TextEncoder: kind(typeof TextEncoder === "function" ? TextEncoder : undefined),
    TextDecoder: kind(typeof TextDecoder === "function" ? TextDecoder : undefined),
    AbortController: kind(typeof AbortController === "function" ? AbortController : undefined),
    Promise: kind(typeof Promise === "function" ? Promise : undefined),
    allSettled: kind(Promise && Promise.allSettled),
    fetch: kind(typeof fetch === "function" ? fetch : undefined),
    DOMParser: kind(typeof DOMParser === "function" ? DOMParser : undefined),
    queueMicrotask: kind(typeof queueMicrotask === "function" ? queueMicrotask : undefined),
    Client: kind(typeof Client === "function" ? Client : undefined),
    Document: kind(typeof Document === "function" ? Document : undefined)
  });
})()
''';

/// APIs the self-test reports. Used by the screen and by tests.
const jsApiSelfTestNames = <String>[
  'setTimeout',
  'clearTimeout',
  'setInterval',
  'clearInterval',
  'URL',
  'URLSearchParams',
  'btoa',
  'atob',
  'TextEncoder',
  'TextDecoder',
  'AbortController',
  'Promise',
  'allSettled',
  'fetch',
  'DOMParser',
  'queueMicrotask',
  'Client',
  'Document',
];
