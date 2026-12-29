import 'dart:async';
import 'dart:convert';

import 'package:flutter_qjs/flutter_qjs.dart';

/// Timers started by an extension runtime, cleared when the runtime is disposed.
final _timers = <JavascriptRuntime, Map<int, Timer>>{};
var _nextTimerId = 1;

/// Adds the web APIs QuickJS does not provide.
void installJsPolyfills(JavascriptRuntime runtime) {
  final timers = _timers.putIfAbsent(runtime, () => <int, Timer>{});

  runtime.onMessage('polyfill_set_timeout', (dynamic args) {
    final id = _nextTimerId++;
    final ms = (args[0] as num?)?.toInt() ?? 0;
    timers[id] = Timer(Duration(milliseconds: ms < 0 ? 0 : ms), () {
      timers.remove(id);
      runtime.evaluate('globalThis.__runTimer && globalThis.__runTimer($id)');
    });
    return id;
  });
  runtime.onMessage('polyfill_clear_timer', (dynamic args) {
    final id = (args[0] as num?)?.toInt();
    timers.remove(id)?.cancel();
    return null;
  });
  runtime.onMessage('polyfill_btoa', (dynamic args) {
    return base64Encode(utf8.encode('${args[0]}'));
  });
  runtime.onMessage('polyfill_atob', (dynamic args) {
    return utf8.decode(base64Decode('${args[0]}'));
  });

  runtime.evaluate(r'''
(function () {
  if (typeof globalThis.clearTimeout !== "function") {
    globalThis.setTimeout = function (fn, ms) {
      var id = sendMessage("polyfill_set_timeout", JSON.stringify([ms || 0]));
      globalThis.__timerFns = globalThis.__timerFns || {};
      globalThis.__timerFns[id] = fn;
      return id;
    };
    globalThis.clearTimeout = function (id) {
      sendMessage("polyfill_clear_timer", JSON.stringify([id]));
      if (globalThis.__timerFns) delete globalThis.__timerFns[id];
    };
    globalThis.__runTimer = function (id) {
      var fn = globalThis.__timerFns && globalThis.__timerFns[id];
      if (globalThis.__timerFns) delete globalThis.__timerFns[id];
      if (typeof fn === "function") fn();
    };
  }
  if (typeof globalThis.setInterval !== "function") {
    globalThis.setInterval = function (fn, ms) {
      var id = sendMessage("polyfill_set_timeout", JSON.stringify([ms || 0]));
      globalThis.__intervals = globalThis.__intervals || {};
      globalThis.__intervals[id] = true;
      function tick() {
        if (!globalThis.__intervals[id]) return;
        fn();
        if (!globalThis.__intervals[id]) return;
        var next = sendMessage("polyfill_set_timeout", JSON.stringify([ms || 0]));
        globalThis.__intervals[next] = true;
        delete globalThis.__intervals[id];
        id = next;
        globalThis.__timerFns = globalThis.__timerFns || {};
        globalThis.__timerFns[id] = tick;
      }
      globalThis.__timerFns = globalThis.__timerFns || {};
      globalThis.__timerFns[id] = tick;
      return id;
    };
    globalThis.clearInterval = function (id) {
      if (globalThis.__intervals) delete globalThis.__intervals[id];
      clearTimeout(id);
    };
  }
  if (typeof globalThis.btoa !== "function") {
    globalThis.btoa = function (value) {
      return sendMessage("polyfill_btoa", JSON.stringify([String(value)]));
    };
  }
  if (typeof globalThis.atob !== "function") {
    globalThis.atob = function (value) {
      return sendMessage("polyfill_atob", JSON.stringify([String(value)]));
    };
  }
  if (typeof globalThis.queueMicrotask !== "function") {
    globalThis.queueMicrotask = function (fn) {
      Promise.resolve().then(fn);
    };
  }
  if (typeof Promise.allSettled !== "function") {
    Promise.allSettled = function (items) {
      return Promise.all(Array.from(items).map(function (item) {
        return Promise.resolve(item).then(
          function (value) { return { status: "fulfilled", value: value }; },
          function (reason) { return { status: "rejected", reason: reason }; }
        );
      }));
    };
  }
  if (typeof globalThis.TextEncoder !== "function") {
    globalThis.TextEncoder = function () {};
    globalThis.TextEncoder.prototype.encode = function (input) {
      var str = String(input == null ? "" : input);
      var bytes = [];
      for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        if (code < 0x80) bytes.push(code);
        else if (code < 0x800) {
          bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
        } else if (code >= 0xd800 && code <= 0xdbff) {
          var next = str.charCodeAt(++i);
          var point = 0x10000 + ((code & 0x3ff) << 10) + (next & 0x3ff);
          bytes.push(
            0xf0 | (point >> 18),
            0x80 | ((point >> 12) & 0x3f),
            0x80 | ((point >> 6) & 0x3f),
            0x80 | (point & 0x3f)
          );
        } else {
          bytes.push(
            0xe0 | (code >> 12),
            0x80 | ((code >> 6) & 0x3f),
            0x80 | (code & 0x3f)
          );
        }
      }
      return new Uint8Array(bytes);
    };
  }
  if (typeof globalThis.TextDecoder !== "function") {
    globalThis.TextDecoder = function () {};
    globalThis.TextDecoder.prototype.decode = function (input) {
      var bytes = input instanceof Uint8Array ? input : new Uint8Array(input || []);
      var out = "";
      for (var i = 0; i < bytes.length; ) {
        var b = bytes[i++];
        if (b < 0x80) out += String.fromCharCode(b);
        else if (b < 0xe0) out += String.fromCharCode(((b & 0x1f) << 6) | (bytes[i++] & 0x3f));
        else if (b < 0xf0) {
          out += String.fromCharCode(
            ((b & 0x0f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f)
          );
        } else {
          var point =
            ((b & 0x07) << 18) |
            ((bytes[i++] & 0x3f) << 12) |
            ((bytes[i++] & 0x3f) << 6) |
            (bytes[i++] & 0x3f);
          point -= 0x10000;
          out += String.fromCharCode(0xd800 + (point >> 10), 0xdc00 + (point & 0x3ff));
        }
      }
      return out;
    };
  }
  if (typeof globalThis.URLSearchParams !== "function") {
    globalThis.URLSearchParams = function (init) {
      this._pairs = [];
      if (typeof init === "string") {
        var text = init.charAt(0) === "?" ? init.slice(1) : init;
        if (text) {
          var parts = text.split("&");
          for (var i = 0; i < parts.length; i++) {
            var eq = parts[i].indexOf("=");
            var key = eq < 0 ? parts[i] : parts[i].slice(0, eq);
            var value = eq < 0 ? "" : parts[i].slice(eq + 1);
            this._pairs.push([decodeURIComponent(key.replace(/\+/g, " ")), decodeURIComponent(value.replace(/\+/g, " "))]);
          }
        }
      } else if (init && typeof init === "object") {
        for (var name in init) this._pairs.push([name, String(init[name])]);
      }
    };
    globalThis.URLSearchParams.prototype.get = function (key) {
      for (var i = 0; i < this._pairs.length; i++) if (this._pairs[i][0] === key) return this._pairs[i][1];
      return null;
    };
    globalThis.URLSearchParams.prototype.set = function (key, value) {
      this.delete(key);
      this._pairs.push([String(key), String(value)]);
    };
    globalThis.URLSearchParams.prototype.append = function (key, value) {
      this._pairs.push([String(key), String(value)]);
    };
    globalThis.URLSearchParams.prototype.delete = function (key) {
      this._pairs = this._pairs.filter(function (pair) { return pair[0] !== key; });
    };
    globalThis.URLSearchParams.prototype.has = function (key) {
      return this.get(key) !== null;
    };
    globalThis.URLSearchParams.prototype.toString = function () {
      return this._pairs.map(function (pair) {
        return encodeURIComponent(pair[0]) + "=" + encodeURIComponent(pair[1]);
      }).join("&");
    };
  }
  if (typeof globalThis.URL !== "function") {
    globalThis.URL = function (url, base) {
      var href = String(url);
      if (base && href.indexOf("://") < 0) {
        var root = String(base);
        if (href.charAt(0) === "/") {
          var match = root.match(/^[a-zA-Z]+:\/\/[^/]+/);
          href = (match ? match[0] : root) + href;
        } else {
          href = root.replace(/\/?$/, "/") + href;
        }
      }
      this.href = href;
      var parsed = href.match(/^([a-zA-Z]+:)\/\/([^/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/);
      this.protocol = parsed ? parsed[1] : "";
      this.host = parsed ? parsed[2] : "";
      this.hostname = this.host.split(":")[0];
      this.pathname = parsed && parsed[3] ? parsed[3] : "/";
      this.search = parsed && parsed[4] ? parsed[4] : "";
      this.hash = parsed && parsed[5] ? parsed[5] : "";
      this.origin = this.protocol + "//" + this.host;
      this.searchParams = new URLSearchParams(this.search);
    };
    globalThis.URL.prototype.toString = function () { return this.href; };
  }
  if (typeof globalThis.AbortController !== "function") {
    globalThis.AbortController = function () {
      this.signal = { aborted: false, onabort: null };
      var signal = this.signal;
      this.abort = function () {
        signal.aborted = true;
        if (typeof signal.onabort === "function") signal.onabort();
      };
    };
  }
  if (typeof globalThis.fetch !== "function") {
    globalThis.fetch = async function (url, options) {
      options = options || {};
      var signal = options.signal;
      if (signal && signal.aborted) {
        var aborted = new Error("AbortError");
        aborted.name = "AbortError";
        throw aborted;
      }
      var client = new Client();
      var method = String(options.method || "GET").toUpperCase();
      var headers = options.headers || {};
      var timeoutMs = options.timeout || 30000;
      var requestId = signal ? ("fetch-" + Date.now() + "-" + Math.random()) : "";
      var callOptions = { retry: options.retry };
      if (requestId) callOptions.requestId = requestId;
      var request;
      if (method === "GET") request = client.get(String(url), headers, timeoutMs, callOptions);
      else if (method === "HEAD") request = client.head(String(url), headers, timeoutMs, callOptions);
      else if (method === "PUT") request = client.put(String(url), headers, options.body, timeoutMs, callOptions);
      else if (method === "DELETE") request = client.delete(String(url), headers, options.body, timeoutMs, callOptions);
      else if (method === "PATCH") request = client.patch(String(url), headers, options.body, timeoutMs, callOptions);
      else request = client.post(String(url), headers, options.body, timeoutMs, callOptions);
      var response = await new Promise(function (resolve, reject) {
        var settled = false;
        if (signal) {
          var previous = signal.onabort;
          signal.onabort = function () {
            if (typeof previous === "function") previous();
            sendMessage("http_cancel", JSON.stringify([requestId]));
            if (settled) return;
            settled = true;
            var error = new Error("AbortError");
            error.name = "AbortError";
            reject(error);
          };
        }
        request.then(function (value) {
          if (settled) return;
          settled = true;
          resolve(value);
        }, function (error) {
          if (settled) return;
          settled = true;
          reject(error);
        });
      });
      return {
        ok: response.statusCode >= 200 && response.statusCode < 300,
        status: response.statusCode,
        headers: response.headers,
        text: async function () { return response.body; },
        json: async function () { return JSON.parse(response.body); }
      };
    };
  }
  if (typeof globalThis.DOMParser !== "function") {
    globalThis.DOMParser = function () {};
    globalThis.DOMParser.prototype.parseFromString = function (html) {
      return new Document(html);
    };
  }
})();
''');
}

/// Cancels timers owned by [runtime].
void disposeJsPolyfills(JavascriptRuntime runtime) {
  final timers = _timers.remove(runtime);
  if (timers == null) return;
  for (final timer in timers.values) {
    timer.cancel();
  }
}
