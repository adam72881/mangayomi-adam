# Extension developer documentation

This file is the contract for a JavaScript extension on Mangayomi **0.9.98**
(API version **4**). Every statement below was checked against the app code
on this branch. Build number **0.9.98+141**. Per le novità della 141, vedi la sezione 19.

An extension written for upstream Mangayomi 0.9.97 still runs. Extra
arguments are ignored by an older function signature. The class name must be
`DefaultExtension`, and it must extend `MProvider`.

The runtime evaluates:

```javascript
var extention = new DefaultExtension();
```

`this.source` is the installed source object: `id`, `name`, `lang`,
`baseUrl`, `apiUrl`, `iconUrl`, `typeSource`, `itemType`, `version`,
`isNsfw`, `hasCloudflare`, and the other stored fields.

## What this app changes from 0.9.97

- Popular and Latest receive the current filters.
- Episodes can arrive one page at a time through `getEpisodes`.
- Home sections, related titles, a string cache, login, and capability flags
  are available.
- Photo rows inside a folder are hidden. Covers and thumbnails are not.
- There is no visible web-view button. A hidden web view still solves
  Cloudflare checks and runs scripts the extension asks for.
- iOS does not enter Picture-in-Picture.
- An entry whose `getDetail` sets `hasDiscussion: true` can show a
  Discussione tab. Posts come from `getForumPosts`. See section 16.

## 1. JavaScript engine

The engine is QuickJS through `flutter_qjs`. The app then installs the
polyfills and helpers below. The in-app self-test checks that each of these
names exists.

### Installed by the app

| Name | What it actually does |
| --- | --- |
| `setTimeout(fn, ms)` | Calls `fn` once after `ms` milliseconds. A negative delay becomes 0. Extra callback arguments are not passed. |
| `clearTimeout(id)` | Cancels that timer. |
| `setInterval(fn, ms)` | Repeats `fn`. Each tick schedules the next timeout. |
| `clearInterval(id)` | Stops the interval. |
| `btoa(value)` | UTF-8 encodes the string, then Base64. This is not the browser Latin-1 `btoa`. |
| `atob(value)` | Base64-decodes, then UTF-8 decodes the bytes. |
| `TextEncoder` | `encode(input)` returns a `Uint8Array` of UTF-8 bytes. `null` becomes `""`. |
| `TextDecoder` | `decode(input)` reads a `Uint8Array` or array-like as UTF-8. There is no encoding argument and no `fatal` option. |
| `URL(url, base)` | Sets `href`, `protocol`, `host`, `hostname`, `pathname`, `search`, `hash`, `origin`, and `searchParams`. A relative `url` needs `base`. `toString()` returns `href`. Changing `searchParams` later does not rewrite `href`. |
| `URLSearchParams(init)` | Accepts a query string, with or without `?`, or a plain object. Methods: `get`, `set`, `append`, `delete`, `has`, `toString`. |
| `AbortController` | `signal.aborted` and `signal.onabort` work. `fetch` reads the signal and cancels the request. |
| `fetch(url, options)` | See the limits below. |
| `DOMParser` | `parseFromString(html)` returns `new Document(html)`. The MIME type argument is ignored. |
| `Promise.allSettled` | Added when QuickJS does not already provide it. |
| `queueMicrotask` | Added when missing. It uses `Promise.resolve().then`. |
| `console.log`, `console.warn`, `console.error` | One argument. An object is `JSON.stringify`ed. All three write the same diagnosis event. |
| `Client` | The HTTP client. See section 2. |
| `Document` and `Element` | HTML parsing. See below. |
| `SharedPreferences` | Reads and writes this extension's settings. |
| `mangayomi` | Capability flags and the cache. |
| String helpers | `substringAfter`, `substringAfterLast`, `substringBefore`, `substringBeforeLast`, `substringBetween`. |
| Crypto and unpack helpers | `cryptoHandler`, `encryptAESCryptoJS`, `decryptAESCryptoJS`, `decryptAESGCM`, `deobfuscateJsPassword`, `unpackJs`, `unpackJsAndCombine`, `parseDates`. |
| Hidden web view | `evaluateJavascriptViaWebview(url, headers, scripts, time = 30)` and `waitForWebView(url, headers, selector, time = 30)`. |
| HLS | `createHlsProxyUrl(url, headers = {})`. |
| EPUB | `parseEpub(bookName, url, headers)` and `parseEpubChapter(bookName, url, headers, chapterTitle)`. |
| Extractors | `sibnetExtractor`, `myTvExtractor`, `okruExtractor`, `voeExtractor`, `vidBomExtractor`, `streamlareExtractor`, `sendVidExtractor`, `yourUploadExtractor`, `gogoCdnExtractor`, `doodExtractor`, `streamTapeExtractor`, `mp4UploadExtractor`, `streamWishExtractor`, `filemoonExtractor`, `quarkVideosExtractor`, `ucVideosExtractor`, `quarkFilesExtractor`, `ucFilesExtractor`. |

### `fetch` limits

```javascript
const response = await fetch(url, { method: "GET", headers: {}, body: null });
response.ok;       // status 200-299
response.status;
response.headers;
await response.text();
await response.json();
```

- `GET` calls `Client.get`. `HEAD` calls `Client.head`. `PUT`, `PATCH`, and
  `DELETE` call the matching `Client` method. Any other method calls
  `Client.post`.
- There is no `arrayBuffer`, `blob`, `redirect`, or `credentials` option.
- `options.timeout` is milliseconds. The default is 30000. The value is
  clamped between 1000 and 120000.
- `options.signal` from `AbortController` cancels the underlying request and
  rejects the `fetch` promise with `AbortError`. A cancelled request is not
  retried. `requestId` is sent only when a signal is present.
- `options.retry` is passed through to the client.
- The body is passed through as `options.body`. A string is sent as-is. A map
  is JSON, or form-encoded when the content type is
  `application/x-www-form-urlencoded`.

### `Document` and `Element`

`new Document(html)` parses an HTML string.

Document: `body`, `documentElement`, `head`, `parent`, `text`, `outerHtml`,
`select(selector)`, `selectFirst(selector)`, `xpath(xpath)`,
`xpathFirst(xpath)`, `getElementById(id)`, `getElementsByTagName(name)`,
`getElementsByClassName(name)`, `children`, `attr(name)`, `hasAttr(name)`.

Element: `text`, `outerHtml`, `innerHtml`, `className`, `localName`,
`namespaceUri`, `getSrc`, `getImg`, `getHref`, `getDataSrc`,
`previousElementSibling`, `nextElementSibling`, `children`,
`select`, `selectFirst`, `xpath`, `xpathFirst`, `attr`, `hasAttr`,
`getElementsByTagName`, `getElementsByClassName`.

Selectors use the Dart `html` package, not a browser DOM.

### Not available

These are not installed. Do not call them:

- `window`, `document`, `navigator`, `location`, `history`
- `localStorage`, `sessionStorage`, `indexedDB`
- `XMLHttpRequest`, `WebSocket`, `EventSource`
- `Worker`, `importScripts`
- `crypto.subtle`
- `Blob`, `File`, `FormData`, `Headers`, `Request`, `Response` as browser classes
- `URLSearchParams` iteration: no `forEach`, `keys`, `values`, `entries`, `sort`, or `size`
- `URL` fields `username`, `password`, `port`, and `URL.canParse`
- `console.info`, `console.debug`, `console.table`, and extra `console.log` arguments
- Node APIs: `require`, `process`, `Buffer`, `module`

QuickJS built-ins such as `JSON`, `Math`, `Date`, `Promise`, `Map`, `Set`,
`Array`, and `Uint8Array` are the engine's own. The app does not add a
browser environment on top of them.

Timers are cancelled when the runtime is disposed.

## 2. HTTP client

```javascript
const client = new Client();
// Optional request options, reused for this client:
// new Client({ followRedirects: true, maxRedirects: 5 })
```

`reqcopyWith` may set `followRedirects`, `maxRedirects`, `contentLength`,
and `persistentConnection`. Each call also takes `timeoutMs`.

### Methods

| Call | Result |
| --- | --- |
| `await client.get(url, headers, timeoutMs, options)` | Response object |
| `await client.head(url, headers, timeoutMs, options)` | Response object |
| `await client.post(url, headers, body, timeoutMs, options)` | Response object |
| `await client.put(url, headers, body, timeoutMs, options)` | Response object |
| `await client.delete(url, headers, body, timeoutMs, options)` | Response object |
| `await client.patch(url, headers, body, timeoutMs, options)` | Response object |
| `await client.postJson(url, headers, body, timeoutMs)` | Sets `Content-Type: application/json`. A string body is sent unchanged. Any other body is `JSON.stringify`ed once. |
| `await client.postForm(url, headers, body, timeoutMs)` | Sets `Content-Type: application/x-www-form-urlencoded`. A string is sent unchanged. An object becomes `URLSearchParams`. |
| `await client.postRaw(url, headers, body, timeoutMs)` | `post` with the headers you pass. |
| `await client.getBytes(url, headers, timeoutMs)` | `{ statusCode, headers, bodyBytes }` where `bodyBytes` is Base64. |

`timeoutMs` is optional. Omitted, it is 30000. Values below 1000 become
1000. Values above 120000 become 120000.

`options` is optional. `{ retry: true }` lets `PUT`, `PATCH`, and `DELETE`
retry. `{ retry: false }` stops `GET` and `HEAD` from retrying.

There is no `client.bytes` and no `client.raw`. Use `getBytes` and `postRaw`.

### Response object

`get`, `head`, `post`, `put`, `delete`, and `patch` return:

- `body` string
- `headers` object
- `statusCode` number
- `reasonPhrase`
- `isRedirect`
- `persistentConnection`
- `request` with `method`, `url`, and the request headers

The body is text. Binary data must use `getBytes`.

### Timeout, retry, and rate limit

Every `Client` request, including `getBytes`, uses the per-call timeout.
The default is **30 seconds**.

For `get`, `head`, `post`, `put`, `delete`, and `patch`:

- A response is retried only after a thrown error or timeout, HTTP **429**,
  or HTTP **5xx**. A cancelled request is not retried.
- A Cloudflare or DDoS-Guard challenge is solved in the hidden engine, then
  the same request is retried once with the clearance cookie and matching
  User-Agent. That retry is separate from the 429/5xx loop.
- `GET` and `HEAD` retry unless `retry` is false. `POST`, `PUT`, `PATCH`, and
  `DELETE` retry only when `retry` is true.
- At most **3** attempts. A successful first response returns immediately.
- After a 429, the client waits for `Retry-After` as whole seconds, clamped
  between 1 and 30. A missing or non-numeric header waits 1 second.
- After a timeout or 5xx, the wait is `200 * attempt` milliseconds.
- If every attempt throws, the last error is thrown to the extension.

`getBytes` is different: it retries once after HTTP 429, using the same
`Retry-After` wait. It does not use the 3-attempt loop.

Per host, for every method including `getBytes`:

- At most **4** requests in flight.
- After the first request to a host, the next request to that host waits
  until **200 ms** have passed since the previous one started. The first
  request is not delayed.
- These limits are fixed. An extension cannot change them.

### JSON body and double encoding

When the request headers contain `Content-Type` with `application/json`:

- A string body is sent as-is.
- An object body is `JSON.stringify`ed by the app.

So `postJson` must receive either an object or an already serialized string.
Passing a string is safe. Passing the same object to `post` without a JSON
content type does not use this path: the Dart HTTP client then receives the
map as the body.

Headers values are converted to strings.

### Cookies and login headers on requests

`Client` requests for an installed source also attach:

- Cookies already stored for that host.
- The login session for that source, when one exists. See section 6.

The app stores cookies on its own. An extension does not parse `Set-Cookie`.
Every extension HTTP response, including each redirect hop, is read for
`Set-Cookie`. `Domain`, `Path`, `Expires`, and `Max-Age` are kept. A cookie
with no expiry stays until the site replaces it or the reader deletes that
site. Expired cookies are dropped before the next request.

Cookies captured by the hidden Cloudflare view, and by the age or user
verification page, go into the same store. They survive an app restart
until they expire. Settings › Browse › **Accessi salvati** lists each site,
its expiry, and **Cancella**.

Cloudflare challenge pages are detected by the HTTP client (`cf-mitigated:
challenge`, or the interstitial body) and solved in the hidden web view,
then the original request is retried once. The extension does not need to
open a web view for that.

A JSON API host such as `api.iwara.tv` is not loaded in the hidden engine.
The solve runs on the extension `baseUrl` (or `www.` plus the registrable
domain). `cf_clearance` is stored for that registrable domain, so
`www.iwara.tv` and `api.iwara.tv` share it, and the retried request uses the
same User-Agent as the hidden engine.

If the challenge still cannot be solved, `Client` rejects with an `Error`
whose `message` is the readable text, and whose `statusCode`, `status`, and
`response.statusCode` are the HTTP status (usually 403). Do not expect a
bare string.

### Source-call timeout

Each `getPopular`, `getLatestUpdates`, `search`, `getDetail`, and other
source method may run for **120 seconds**. That matches the maximum
`Client` `timeoutMs` (120000). A first HTTP attempt of 55 seconds is
allowed. The app disposes the runtime when that limit is hit, so a later
call is not stuck behind the timed-out one.

`Client` itself still defaults to 30 seconds per HTTP request.

## 3. Schemas

### List page

`getPopular`, `getLatestUpdates`, and `search` return:

```javascript
{
  list: [ /* list items */ ],
  hasNextPage: false
}
```

`hasNextPage` must be a boolean. The parser assigns the value directly.

### List item

Used by browse lists, home-section items, and `getRelated`.

| Field | Type | Notes |
| --- | --- | --- |
| `name` | string | Required for the row to be useful. |
| `link` | string | Opened as the detail URL. |
| `imageUrl` | string | `https` URL, `data:image/...;base64,...`, or raw Base64 of a JPEG, PNG, GIF, or WebP. |
| `description` | string | |
| `author` | string | Also used by **Altro di questo autore**. |
| `artist` | string | |
| `status` | number | `0` ongoing, `1` completed, `2` on hiatus, `3` canceled, `4` publishing finished. Anything else is unknown. |
| `genre` | string array | |
| `chapters` or `episodes` | array | Detail payload. Lists usually omit this. |
| `kind` | string | `profile`, `album`, `live`, `folder`, or `category`. |
| `videoCount` | number | |
| `imageCount` | number | |

A browse list item does **not** read `mediaType`. Photo hiding on a browse
list uses only `kind`, `videoCount`, and `imageCount`.

### Home section

`getHomeSections` returns an array. Each element:

| Field | Type | Notes |
| --- | --- | --- |
| `id` | string | Falls back to `title`. |
| `title` | string | Falls back to `name`. Shown above the row. |
| `layout` | string | `grid` is a vertical grid. Any other value, including `carousel`, is a horizontal row. |
| `icon` | string | Shown beside the title. An `http` value is loaded as an image. Any other non-empty value is shown as text. |
| `items` or `list` | list items | The browse page shows these items. |
| `hasNextPage` | boolean | When true, scrolling the section calls `getSection` for the next page. |

`getSection(id, page, filters)` returns one section object. The browse page
calls it when a section is empty, when the reader scrolls to the end of a
section that has `hasNextPage`, and when the reader taps **Aggiorna
sezione**. Page 1 replaces the section. Later pages append items whose
`link` is not already shown. The current filters are passed. If
`getHomeSections` is missing or returns an empty list, the page keeps
Popular and Latest.

### Detail

`getDetail(url)` returns one list item, plus `chapters` or `episodes`.

If the extension overrides `getEpisodes`, the detail screen replaces that
chapter list with the first `getEpisodes` page.

`hasDiscussion: true` on that object shows **Video | Discussione** on the
detail page. Opening the entry does not call `getForumPosts`. Posts load
when the reader opens Discussione.

### Episode or folder row

| Field | Type | Notes |
| --- | --- | --- |
| `name` | string | |
| `url` | string | Required. A row with an empty URL is skipped. |
| `id` | string | Stable id. History and watched state use it when present. |
| `dateUpload` | string | Milliseconds since epoch, as a string. |
| `scanlator` | string | |
| `isFiller` | boolean | |
| `thumbnailUrl` | string | Same image forms as `imageUrl`. |
| `description` | string | |
| `duration` | string | Shown on the row when non-empty. |
| `resolution` | string | Shown on the row. |
| `downloadSize` | string | Shown on the row. |
| `format` | string | Shown on the row. |
| `author` | string | Shown on the row. |
| `kind` | string | `folder`, `album`, `category`, and `profile` open another detail page. `live`, `video`, and an empty kind open the player or reader. |
| `mediaType` | string | Also accepted as `type`. `image` or `photo` hides the row. |
| `videoCount` | number | |
| `imageCount` | number | |
| `error` | string | `deleted`, `unavailable`, `unreachable`, `session`, `unauthorized`, `rateLimited`, `notLoaded`, or `unsupported`. The row shows an Italian label and **Riprova**. |

### Episode page

```javascript
{
  episodes: [ /* rows */ ],  // chapters or list are also accepted
  hasNextPage: true,
  cursor: "2",
  partial: true,
  pagesDone: 1,
  pagesTotal: 4
}
```

When `partial` is true, the detail screen shows **Elenco parziale**. When
both `pagesDone` and `pagesTotal` are present, it appends `pagesDone/pagesTotal`.
A later page appends rows. A URL or stable id already stored is not inserted
again. The refresh path does not delete stored episodes that the latest
response omitted.

The first page is shown immediately. Scrolling near the bottom, or
**Carica altri episodi**, loads the next page. **Pausa** stops further page
loads. **Riprendi** allows them again.

### Video source

`getVideoList(url)` returns an array. A entry is kept only when both `url`
and `originalUrl` are present.

```javascript
{
  url: "https://cdn.example/v.m3u8",
  originalUrl: "https://example.com/watch/1",
  quality: "1080p",
  headers: { Referer: "https://example.com/" },
  subtitles: [{ file: "https://cdn.example/en.vtt", label: "English" }],
  audios: [{ file: "https://cdn.example/en.m4a", label: "English" }]
}
```

`quality` is shown in the server picker. `headers` are sent with the media
request. Subtitle and audio tracks use `file` and `label`.

### Torrent and magnet sources

Torrent status appears only when playback resolved a torrent info hash.
That happens when the source is a torrent source:

- `typeSource` is `torrent`, compared case-insensitively, or
- the library entry's source name is `torrent`.

Then each `getVideoList` URL is passed to the torrent server:

- A URL that starts with `magnet:?` is a magnet.
- Any other URL is treated as a torrent file URL, including an `https` link
  to a `.torrent` file.

Return the magnet or the torrent file URL in `url`, and the episode page in
`originalUrl`. The player then shows peers, speed, buffer percent, and the
file count. A normal HTTP source does not show that overlay, even if the
URL happens to be a magnet.

### Page list, novels

`getPageList(url)` returns an array of URL strings, or objects with a `url`
field. `getHtmlContent(name, url)` and `cleanHtmlContent(html)` are the
novel hooks.

## 4. Nested folders

A folder is a row, not a separate API.

1. The parent `getDetail` or `getEpisodes` returns a row whose `kind` is
   `folder`, `album`, `category`, or `profile`, and whose `url` is the
   subfolder link.
2. Tapping that row opens a detail page for that link. The app calls
   `getDetail` on the subfolder URL, then `getEpisodes` if the extension
   implements it.
3. The subfolder returns its own rows. Those rows may themselves be folders.
   The app does not fetch a subfolder until it is opened.
4. Back uses the normal detail-page back stack. There is no folder-specific
   back API.

A video row has no folder kind, or `kind: "video"`. Tapping it opens
playback. `kind: "live"` is not treated as a folder; it opens the same way
as a video.

Photo rules, applied in memory to the list already returned:

- A row is hidden when `mediaType` or `kind` contains `image` or `photo`.
- A row is also hidden when the URL or name ends with `.jpg`, `.jpeg`,
  `.png`, `.webp`, `.gif`, `.heic`, `.heif`, `.bmp`, or `.avif`.
- `video`, `folder`, `album`, `category`, `profile`, and `live` are not
  treated as photos.
- A folder is hidden before it is opened only when `kind` is `folder`,
  `album`, or `category`, `videoCount` is `0`, and `imageCount` is greater
  than 0. A missing `videoCount` leaves the folder visible.
- After a folder is opened, if every returned row was a photo, that folder
  is hidden on the parent page.

Covers and episode thumbnails are not rows in this list, so they stay.

Return counts on the parent row when you already know them. Do not open
subfolders just to count photos.

## 5. Preferences

`getSourcePreferences()` returns an array. Each object has a `key` and
exactly one of these objects.

### Text

```javascript
{
  key: "quality",
  editTextPreference: {
    title: "Qualità",
    summary: "Testo mostrato sotto il titolo",
    value: "1080",
    dialogTitle: "Qualità",
    dialogMessage: "Valore salvato",
    text: "1080"
  }
}
```

The settings screen edits `value`. `SharedPreferences.get("quality")`
returns that string.

### Checkbox and switch

```javascript
{ key: "hd", checkBoxPreference: { title: "HD", summary: "", value: true } }
{ key: "dub", switchPreferenceCompat: { title: "Doppiaggio", summary: "", value: false } }
```

Both are shown as a switch. `get` returns the boolean.

### One choice

```javascript
{
  key: "server",
  listPreference: {
    title: "Server",
    summary: "",
    valueIndex: 0,
    entries: ["Principale", "Mirror"],
    entryValues: ["main", "mirror"]
  }
}
```

`get` returns `entryValues[valueIndex]`.

### Several choices

```javascript
{
  key: "langs",
  multiSelectListPreference: {
    title: "Lingue",
    summary: "",
    entries: ["Italiano", "English"],
    entryValues: ["it", "en"],
    values: ["it"]
  }
}
```

`get` returns the array of selected `entryValues`.

### Reading and writing

```javascript
const prefs = new SharedPreferences();
prefs.get("server");                 // typed value for a declared preference
prefs.getString("token", "");        // free string, default if missing
prefs.setString("token", "abc");
```

`get` looks up a declared preference key. It does not read a string stored
with `setString`.

### Change hook

After the user saves a preference, the app calls
`onPreferenceChanged(key, value)`. `value` is the same typed value `get`
would return. Errors from this hook are ignored.

### Button

```javascript
{
  key: "clear_cache",
  buttonPreference: {
    title: "Svuota cache",
    summary: "Cancella i dati temporanei",
    buttonText: "Svuota"
  }
}
```

Tapping the button calls `onPreferenceAction(key)` and shows a loading
indicator. The result is shown in a snackbar. A thrown error shows
**Azione non riuscita**. After the action, the app calls
`refreshPreferences()`.

### Dependent settings

Any preference may set `dependsOn` to another preference `key` and
`showWhen` to the value that must match. The row stays hidden until then.
An empty `showWhen` shows the row for any parent value.

The compared value is:

- list: `entryValues[valueIndex]`
- checkbox or switch: `true` or `false`
- text: the saved string
- multi-select: selected values joined by commas

### Refresh

**Aggiorna preferenze** calls `refreshPreferences()`. If the extension does
not override it, the base method returns `getSourcePreferences()`. Saved
values are copied onto the new list, then saved again.

Export and import keep the previous JSON shape. A button, `dependsOn`, and
`showWhen` are extra fields. An older export without them still imports.

### Export and import

**Esporta impostazioni** shares a JSON array of the current preference
objects, in the same shape `getSourcePreferences` returns, plus stored
`id` and `sourceId` fields.

**Importa impostazioni** asks for that JSON, then asks before overwriting.
Import accepts a JSON array of those objects and saves each one. A value
that is not an array fails with **Importazione non riuscita**.

## 6. Login

```javascript
supportsLogin() { return true; }

getLoginFields() {
  return [
    { key: "username", label: "Username", type: "text" },
    { key: "password", label: "Password", type: "password" },
    { key: "email", label: "Email", type: "email" },
    { key: "otp", label: "Codice", type: "otp", optional: true }
  ];
}

async login(fields) {
  // fields is { username: "...", password: "..." }
  return {
    cookies: "session=abc",          // string, or { session: "abc" }
    headers: { Authorization: "Bearer ..." },
    tokens: { "X-Token": "..." }     // copied into headers when the header is absent
  };
}

async logout() {}
```

When it runs:

- The extension detail page calls `supportsLogin()`. If true, it shows
  **Login**, or **Log in again** when a session is already stored.
- Opening login calls `getLoginFields()`. The dialog shows one text field
  per entry. `type: "password"` hides the text. `type: "email"` uses an
  email keyboard. Any other type is a normal text field.
- A required field left empty blocks the dialog. An optional empty field is
  omitted from the map passed to `login`.
- A `password` field is passed through unchanged, including leading or
  trailing spaces. Other fields are trimmed.
- On success, the app stores the field map and the returned session in
  platform secure storage. They are not written to settings or logs.
  Listing, detail, and extension caches for that source are dropped, and
  an open browse or detail page reloads with the new session.
- **Logout** calls `logout()`, then deletes the stored fields and session,
  even if `logout()` throws. The same caches are dropped.

How the session is reused:

- Later `Client` requests add session headers and cookies only when the
  request host is the source host, a subdomain of it, or a host listed in
  `allowedLoginDomains` on the `login` result. CDN, image, and translation
  hosts do not receive the session unless the extension declares them.
  Each request reads the saved session from storage, so every isolate
  worker, including a worker that was restarted, uses the session from the
  latest login or logout.
- `getHeaders` is still called for source headers. Each image request calls
  `getImageHeaders(url)` with the real image URL.
- A login field with `type: "otp"` is never stored. Automatic re-login does
  not run when the source declares an OTP field. The reader enters a new code.
- `LOGIN_FAILED` means the credentials were rejected. `NOT_LOGGED_IN` means
  the session expired. `NEEDS_USER_VERIFICATION` optionally followed by an
  `https` URL opens **Verifica richiesta dal sito** for that check only.

When a source call throws an error whose text contains `NOT_LOGGED_IN` or
`not logged in`, the app calls `login` once with the stored fields and
retries the original call once. If nothing is stored, the reader is told to
log in again. The login call itself is not retried this way.

Throw `NOT_LOGGED_IN` from `getPopular`, `getLatestUpdates`, `search`,
`getDetail`, `getEpisodes`, `getVideoList`, or any other source call. Do
not only set it on one episode row.

## 7. Diagnosis, console, and capability flags

### Console

```javascript
console.log("Example: popular page " + page);
console.warn("Example: empty list");
console.error("Example: parse failed");
```

Each call records a `console` diagnosis event. The three functions are
otherwise the same. Only the first argument is recorded.

**Registro estensione**, on the extension detail page, shows recent events
for that extension: console lines, HTTP lines, and JavaScript errors. The
screen can copy or share the redacted text. The log keeps the latest 200
events.

A console event is stored with the extension name, so it appears in
**Registro estensione** even when the message does not repeat that name.

HTTP events record method, URL, and status, with the source name. They do
not record response bodies. JavaScript errors record the function and line
when the engine reports `at name (file:line)`.

Do not log passwords, cookies, tokens, or full login responses. The report
redacts known secret patterns, and a log line can still be copied.

### Capability flags

```javascript
mangayomi.apiVersion; // 4
mangayomi.appVersion; // "0.9.98"
mangayomi.build;      // 141
mangayomi.os;         // Platform.operatingSystem, for example "ios"
mangayomi.features;   // array of the flags below
mangayomi.has("episodes");
```

| Flag | Meaning |
| --- | --- |
| `polyfills` | The web polyfills in section 1 are installed. |
| `http` | `Client` is available, including retry and the host limit. |
| `filtersOnLists` | `getPopular` and `getLatestUpdates` receive the filter list. |
| `episodes` | The runtime can call `getEpisodes`. |
| `webview` | Hidden web view helpers exist. This is not a visible browser button. |
| `homeSections` | The runtime can call `getHomeSections` and `getSection`. |
| `cache` | `mangayomi.cache` exists. |
| `imageHeaders` | `getImageHeaders` exists. |
| `login` | The login hooks exist. |
| `related` | The runtime can call `getRelated`. |
| `partialEpisodes` | Episode pages may set `hasNextPage` and `cursor`. |
| `stableEpisodeIds` | Episode `id` is stored and used for history. |
| `dependentFilters` | Filters may set `dependsOn` and `showWhen`. |
| `forumPosts` | The runtime can call `getForumPosts`. |

`mangayomi.has(name)` is true only when `name` is in that array.

### Cache

```javascript
mangayomi.cache.set("key", "value", 60000);
mangayomi.cache.get("key");    // string, or null when missing or expired
mangayomi.cache.remove("key");
mangayomi.cache.clear();
```

- The value is stored with `String(value)`.
- The third argument is a lifetime in milliseconds. The bridge sends `0`
  when the lifetime is omitted, and a lifetime of 0 expires immediately.
  Pass a positive number of milliseconds.
- The cache is per extension, in memory, at most 200 entries and 512 KiB.
  The oldest entry is dropped when either cap is exceeded.
- Updating the extension clears its cache and its listing cache.

Popular, Latest, and search pages are also cached by the app for 3 minutes.
Pull to refresh bypasses that listing cache.

## 8. Errors

Throw from the function that failed. The reader sees the extension name and
the message. A JavaScript stack of the form `at name (file:line)` adds the
function and line.

HTTP failures from `Client` are `Error` objects. Read `error.message` and
`error.statusCode` (also `error.status` and `error.response.statusCode`).
A Cloudflare challenge that the hidden engine could not clear uses status
403 and a message that names the source.

```javascript
throw new Error("NOT_LOGGED_IN");
throw new Error("RATE_LIMITED");
throw new Error("Cloudflare");
```

The app maps the message text, case-insensitively:

| Text in the error | What the reader is told |
| --- | --- |
| `LOGIN_FAILED` | Nome utente o password errati. |
| `not_logged_in`, `not logged in`, `login expired` | The source needs a new login. `NOT_LOGGED_IN` also triggers one automatic re-login. |
| `cloudflare` | The source is blocked by a Cloudflare browser check. |
| `timeout`, `timed out`, `isolate response timeout` | The source took too long. |
| `socketexception`, `failed host lookup`, `connection refused`, `network is unreachable`, `connection reset` | The source could not be reached. |
| anything else | The text the extension threw. The original text stays available to copy. |

`RATE_LIMITED` is not a special reader message. The HTTP client already
retries status 429. If the extension still cannot continue, throw an error
whose text says the source failed, and include `rate` or `429` in the text
you log.

Per-episode `error` is separate. It marks one row and shows **Riprova** for
that row. It does not replace a thrown error from `getDetail` or
`getVideoList`.

A missing optional method may throw `"<name> not implemented"`. The app
treats that as "not provided" for optional hooks. Do not use that phrase
for a real failure.

## 9. Filters

The first browse load awaits `getFilterList({ filters: currentFilters })`.
Opening Popular, Latest, or Filter does the same. Changing a parent filter
calls it again after a short delay so dependent options can change.
If that call fails, the page keeps the filters already shown.
Saved selections match an option `value`, then its `name`, then the old index.

```javascript
getFilterList() {
  return [
    { type_name: "HeaderFilter", name: "Filtri" },
    { type_name: "SeparatorFilter" },
    { type_name: "TextFilter", name: "Anno", state: "" },
    { type_name: "SelectFilter", name: "Tipo", state: 0, values: [
      { type_name: "SelectOption", name: "Anime", value: "anime" }
    ]},
    { type_name: "SortFilter", name: "Ordine", state: { index: 0, ascending: false }, values: [
      { type_name: "SelectOption", name: "Data", value: "date" }
    ]},
    { type_name: "GroupFilter", name: "Generi", state: [
      { type_name: "CheckBox", name: "Azione", value: "action", state: false },
      { type_name: "TriState", name: "Commedia", value: "comedy", state: 0 }
    ]},
    { type_name: "SelectFilter", name: "Stato", dependsOn: "Tipo", showWhen: "0", state: 0, values: [] }
  ];
}
```

`type_name` must be one of: `SelectFilter`, `SelectOption`, `SeparatorFilter`,
`HeaderFilter`, `TextFilter`, `SortFilter`, `TriState`, `GroupFilter`,
`CheckBox`. Any other value is dropped.

`dependsOn` is the parent filter's `name`. The child stays hidden until the
parent `state`, converted to a string, equals `showWhen`. If `showWhen` is
empty, any parent state shows the child. Only `SelectFilter` stores
`dependsOn` and `showWhen`.

The app saves the last applied selections for that extension and restores
them by filter name the next time the list opens.

`getPopular(page, filters)`, `getLatestUpdates(page, filters)`, and
`search(query, page, filters)` receive that list. A one-argument
`getPopular(page)` still runs, because the extra argument is ignored.

## 10. Other hooks

```javascript
get supportsLatest() { return true; }
getHeaders(url) { return { Referer: this.source.baseUrl }; }
getImageHeaders(url) { return { Referer: this.source.baseUrl }; }
async getCover(url) { return "data:image/jpeg;base64,..."; }
async getRelated(url) {
  return [{ name: "Other", link: "/t/2", imageUrl: "" }];
}
getWebViewUrl(url) { return url; }
```

- `getHeaders` is called with the source `baseUrl`.
- `getImageHeaders(url)` is called with the real image URL for covers,
  thumbnails, episode thumbnails, and reader pages.
- `getCover` is called when a cover is missing. The return value may be an
  `https` URL, a `data:image` URL, or raw Base64 of an image.
- If an episode row has no `thumbnailUrl`, the row calls `getThumbnail(url)`
  after the page is shown. The folder open itself does not wait for it.
- `getRelated` fills **Correlati** with the cover and title. Tapping a
  related title opens its detail page. Tapping a genre, or **Altro di
  questo autore**, searches that text in the same source.
- `getWebViewUrl` is used by the hidden web view. It is not a button.

## 11. How to update an existing extension

1. Keep `id`, `name`, `lang`, and `itemType` unchanged. The installed copy
   is matched by `id`.
2. Raise `version` in both the JavaScript `mangayomiSources` entry and the
   repository index. The app offers an update only when
   `compareVersions(installed, listed) < 0`. Comparison is numeric by
   dotted part. `1.0.0-beta.1` is older than `1.0.0`. Build metadata after
   `+` is ignored.
3. Set `appMinVerReq` to `0.9.98` when the extension uses an API in this
   file. The source is hidden when the app version is older than that.
4. Publish the new `.js` file and update `sourceCodeUrl` if the file name
   changed.
5. After the reader installs the update, the app drops the live runtime,
   the listing cache, and `mangayomi.cache` for that extension. The next
   call loads the new code. The reader does not need to restart the app.
6. Guard new calls:

```javascript
if (typeof mangayomi !== "undefined" && mangayomi.has("episodes")) {
  // use getEpisodes
}
```

An older app has no `mangayomi` object. Check `typeof mangayomi !== "undefined"`
before `mangayomi.has`.

### Repository index

The index URL is a JSON array. Each JavaScript extension is one object.
The parser reads these fields:

| Field | Required | Notes |
| --- | --- | --- |
| `id` | yes | Integer. Must stay stable across updates. |
| `name` | yes | |
| `baseUrl` | yes | |
| `lang` | yes | |
| `version` | yes | String, for example `"1.2.0"`. |
| `sourceCodeUrl` | yes | Absolute URL of the `.js` file. `pkgPath` is not read. |
| `sourceCodeLanguage` | yes | `1` for JavaScript. `0` is Dart, `2` Mihon, `3` LNReader, `4` Aidoku. A missing value is treated as Dart. |
| `itemType` | yes | `0` manga, `1` anime, `2` novel. |
| `iconUrl` | yes | |
| `typeSource` | no | Set `"torrent"` for a torrent source. |
| `isNsfw` | no | |
| `hasCloudflare` | no | Stored on the source. |
| `appMinVerReq` | no | |
| `apiUrl` | no | |
| `dateFormat` | no | |
| `dateFormatLocale` | no | |
| `notes` | no | |

The `mangayomiSources` array inside the `.js` file is the extension's own
metadata. The repository index is what the app downloads when it lists or
updates the extension. Keep `version` the same in both places.

## 12. Complete example

```javascript
const mangayomiSources = [{
  name: "Example",
  lang: "it",
  baseUrl: "https://example.com",
  apiUrl: "",
  iconUrl: "https://example.com/icon.png",
  typeSource: "single",
  itemType: 1,
  isNsfw: false,
  version: "1.1.0",
  sourceCodeUrl: "https://example.com/example.js",
  sourceCodeLanguage: 1,
  appMinVerReq: "0.9.98",
  notes: ""
}];

class DefaultExtension extends MProvider {
  get supportsLatest() { return true; }

  getHeaders(url) {
    return { Referer: this.source.baseUrl };
  }

  getImageHeaders(url) {
    return { Referer: this.source.baseUrl };
  }

  supportsLogin() { return true; }

  getLoginFields() {
    return [
      { key: "username", label: "Username", type: "text" },
      { key: "password", label: "Password", type: "password" }
    ];
  }

  async login(fields) {
    const client = new Client();
    const response = await client.postJson(
      this.source.baseUrl + "/login",
      {},
      { username: fields.username, password: fields.password }
    );
    if (response.statusCode !== 200) throw new Error("NOT_LOGGED_IN");
    const data = JSON.parse(response.body);
    return {
      cookies: data.cookie,
      headers: { Authorization: "Bearer " + data.token }
    };
  }

  async logout() {}

  getSourcePreferences() {
    return [
      {
        key: "server",
        listPreference: {
          title: "Server",
          summary: "Server usato per i video",
          valueIndex: 0,
          entries: ["Principale", "Mirror"],
          entryValues: ["main", "mirror"]
        }
      },
      {
        key: "hd",
        switchPreferenceCompat: { title: "HD", summary: "", value: true }
      },
      {
        key: "clear_cache",
        dependsOn: "hd",
        showWhen: "true",
        buttonPreference: {
          title: "Svuota cache",
          summary: "Visibile solo con HD attivo",
          buttonText: "Svuota"
        }
      }
    ];
  }

  onPreferenceChanged(key, value) {
    console.log("Example preference " + key);
  }

  getFilterList() {
    return [
      {
        type_name: "SelectFilter",
        name: "Tipo",
        state: 0,
        values: [
          { type_name: "SelectOption", name: "Serie", value: "tv" },
          { type_name: "SelectOption", name: "Film", value: "movie" }
        ]
      },
      {
        type_name: "SelectFilter",
        name: "Stato",
        dependsOn: "Tipo",
        showWhen: "0",
        state: 0,
        values: [
          { type_name: "SelectOption", name: "In corso", value: "ongoing" }
        ]
      }
    ];
  }

  async getHomeSections() {
    return [{
      id: "top",
      title: "In evidenza",
      layout: "grid",
      icon: "https://example.com/icon.png",
      items: [],
      hasNextPage: true
    }];
  }

  async getSection(id, page, filters) {
    return {
      id: id,
      title: "In evidenza",
      layout: "grid",
      icon: "https://example.com/icon.png",
      items: [{ name: "Title", link: "/t/1", imageUrl: "", kind: "folder", videoCount: 2, imageCount: 0 }],
      hasNextPage: false
    };
  }

  async getPopular(page, filters) {
    console.log("Example popular " + page);
    const client = new Client();
    const response = await client.get(this.source.baseUrl + "/popular?page=" + page, this.getHeaders());
    if (response.statusCode === 401) throw new Error("NOT_LOGGED_IN");
    const doc = new Document(response.body);
    const list = doc.select("a.item").map((node) => ({
      name: node.text,
      link: node.getHref,
      imageUrl: node.selectFirst("img") ? node.selectFirst("img").getSrc : "",
      kind: "folder",
      videoCount: 1,
      imageCount: 0
    }));
    return { list: list, hasNextPage: list.length > 0 };
  }

  async getLatestUpdates(page, filters) {
    return this.getPopular(page, filters);
  }

  async search(query, page, filters) {
    // URL.searchParams is a snapshot. Changing it does not rewrite href.
    const params = new URLSearchParams();
    params.set("q", query);
    params.set("page", String(page));
    const response = await new Client().get(
      this.source.baseUrl + "/search?" + params.toString(),
      this.getHeaders()
    );
    const doc = new Document(response.body);
    return {
      list: doc.select("a.item").map((node) => ({
        name: node.text,
        link: node.getHref,
        imageUrl: ""
      })),
      hasNextPage: false
    };
  }

  async getDetail(url) {
    return {
      name: "Title",
      link: url,
      imageUrl: "",
      description: "",
      author: "Studio",
      genre: ["Azione"],
      status: 0,
      kind: "folder",
      episodes: [],
      hasDiscussion: true
    };
  }

  async getEpisodes(url, page, cursor) {
    if (page > 1 && !cursor) {
      return { episodes: [], hasNextPage: false };
    }
    return {
      episodes: [
        {
          id: "folder-1",
          name: "Stagione 1",
          url: url + "/season/1",
          kind: "folder",
          videoCount: 1,
          imageCount: 0
        },
        {
          id: "ep-1",
          name: "Episode 1",
          url: url + "/1",
          kind: "video",
          mediaType: "video",
          duration: "24 min",
          resolution: "1080p",
          downloadSize: "300 MB",
          format: "mp4",
          author: "Studio",
          dateUpload: "1710000000000",
          thumbnailUrl: "https://example.com/1.jpg"
        }
      ],
      hasNextPage: false,
      cursor: "",
      partial: false
    };
  }

  async getForumPosts(url, page, cursor) {
    if (typeof mangayomi !== "undefined" && !mangayomi.has("forumPosts")) {
      return { posts: [], hasNextPage: false };
    }
    return {
      posts: [
        {
          id: "p1",
          author: "Ada",
          date: "1710000000000",
          text: "First post",
          url: url + "#p1",
          blocks: [
            { type: "text", text: "First post" },
            { type: "video", url: url + "/1", title: "Episode 1" }
          ]
        }
      ],
      hasNextPage: false,
      page: page,
      totalPages: 1
    };
  }

  async getVideoList(url) {
    const server = new SharedPreferences().get("server");
    console.log("Example video " + server);
    return [{
      url: "https://example.com/v.mp4",
      originalUrl: url,
      quality: "1080p",
      headers: { Referer: this.source.baseUrl },
      subtitles: [{ file: "https://example.com/it.vtt", label: "Italiano" }],
      audios: []
    }];
  }

  async getRelated(url) {
    return [{ name: "Other title", link: "/t/2", imageUrl: "" }];
  }

  async getCover(url) {
    return null;
  }
}
```

A video is opened as a torrent when its URL starts with `magnet:`, ends
with `.torrent`, or the video sets `isTorrent: true` or `type: "torrent"`.
Other videos from the same extension stay HTTP. A source whose index sets
`typeSource` to `torrent` still treats unmarked URLs as torrents, so older
torrent extensions keep working:

```javascript
async getVideoList(url) {
  return [{
    url: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567",
    originalUrl: url,
    quality: "1080p"
  }];
}
```

## 13. iOS limits

- Background time is short. Do not assume a long load continues after the
  app leaves the screen.
- Picture-in-Picture is off.
- Use the hidden web view only through `evaluateJavascriptViaWebview` or
  `waitForWebView`. Do not depend on a visible web view.
- Keep folder opens cheap. Return `videoCount` and `imageCount` on the
  parent row. The app filters the returned list in memory and does not
  walk subfolders to decide what to hide.

## 14. Diagnosi e invio a GitHub

### Diagnosi completa (dalla build 142)

**Impostazioni → Diagnosi completa** avvia i controlli e invia il rapporto
cifrato al [ramo diagnosi](https://github.com/adam72881/mangayomi-adam/tree/diagnosi)
del repository dell’app. Non serve un secondo repository, né la modalità
sviluppatore. Tenere l’app aperta: annullare o interrompere le prove prima
della fine non produce un invio parziale.

Il controllo verifica il motore JavaScript, la sorgente degli aggiornamenti
per iPhone e l’indice. Prova il codice già installato delle fonti riconosciute,
senza eseguire script scaricati dall’indice. Per ogni fonte attiva usa una
copia temporanea con le opzioni predefinite: **Popolari**, una scheda,
**Recenti** e i filtri quando applicabili. Non apre lettori, non esegue
ricerche private e non usa le credenziali o i cookie salvati. Dopo una
richiesta di verifica o un limite di frequenza interrompe quella fonte.
Un HTTP 403 da solo non prova che ci sia una verifica. Per LiveCamRips,
Iwara e XChina distingue pagina iniziale, elenco e risposte API. Non usa
né osserva la sessione di Chrome. Le fasi saltate non sono indicate come
riuscite. Il controllo non certifica il login o la riproduzione di un video.

Il rapporto contiene versione del sistema, app e API, data, estensioni note
con versioni, fasi, esiti, domini, tempi, conteggi, tipi di risposta, stati
HTTP ed eventuale riga JavaScript. Non contiene URL completi, contenuti,
messaggi liberi, credenziali o il registro personale.

**Destinazione pubblica, contenuto cifrato.** La prima volta inserire solo
nell’app un token GitHub con accesso al solo repository `adam72881/mangayomi-adam`,
lettura dei metadati e lettura/scrittura dei contenuti. Il token è salvato
nel portachiavi: non va inserito nel codice, in una segnalazione o in chat.
Il permesso GitHub sui contenuti riguarda il repository, non solo il ramo.
L’app verifica nome e identificativo e scrive solo sul ramo `diagnosi`,
separato da codice e release. Non apre segnalazioni e non avvia compilazioni.

Il nome, i metadati del commit e la dimensione del file sono visibili a tutti.
Il contenuto è protetto prima dell’invio (JWE, RSA-OAEP-256 e A256GCM).
La chiave di lettura resta sul PC del destinatario, protetta dal profilo
Windows. Se la cifratura fallisce, non viene mai spedito il testo originale.
Per un problema temporaneo di rete o del server si riprova una sola volta
con lo stesso file, senza sovrascrivere altri rapporti. Dalla stessa schermata
si può riprovare senza ripetere le prove. **Copia rapporto** copia il testo
locale leggibile: non pubblicarlo sul ramo pubblico.

### Registro manuale

**Impostazioni → Esplora → Diagnosi**, in modalità sviluppatore, conserva
le azioni manuali per il registro recente con i valori sensibili oscurati.
L’invio manuale è separato, richiede un repository privato e non usa mai
il token della diagnosi automatica.

## 15. API status

None of these rows has been tested on an iPhone.

| API | UI-wired | Runtime only | Unit-tested | iPhone |
| --- | --- | --- | --- | --- |
| Listing cache key from full filter state | yes | | yes | no |
| `getImageHeaders(url)` | yes | | yes, helper | no |
| Login session limited to source domains | yes | | yes | no |
| Persistent per-site cookies with expiry | yes | | yes | no |
| OTP not stored | yes | | yes | no |
| Sensitive settings export | yes | | yes | no |
| `AbortController` cancels the request | yes | | yes, cancel registry | no |
| Cover cache clear uses `cacheimagecover` | yes | | yes | no |
| Settings export uses saved values | yes | | yes | no |
| Saved episode cursor survives reopen | yes | | yes | no |
| Retry off for POST unless `retry: true` | yes | | yes | no |
| Diagnosis header with versions | yes | | yes, redaction | no |
| Episode page progress | yes | | no | no |
| Saved episode cursor and page retry | yes | | yes, store | no |
| Per-video torrent or HTTP | yes | | yes | no |
| Async `getFilterList` and dependent reload | yes | | yes, saved values | no |
| `mangayomi.build` | | yes | no | no |
| Cover refresh through `getCover` | yes | | yes, helper | no |
| `NEEDS_USER_VERIFICATION` prompt | yes | | yes, error text | no |

`mangayomi.has(name)` means the runtime lists that flag. It is not, by
itself, proof that a screen calls the hook. The flags in this build match
hooks the UI calls, except `webview`, which is the hidden Cloudflare and
script web view.

## 16. Forum posts

This is a guide for an extension that also has a discussion. The app does
not post. The SimpCity extension is separate; this section is the app
contract.

Guard the call:

```javascript
if (typeof mangayomi !== "undefined" && mangayomi.has("forumPosts")) {
  // implement getForumPosts
}
```

### When the tab appears

1. `getDetail(url)` returns `hasDiscussion: true`.
2. The detail page then shows **Video | Discussione**. Other entries stay
   unchanged.
3. Opening the entry does **not** call `getForumPosts`. That keeps album
   and folder opens as cheap as before.
4. The first `getForumPosts(url, page, cursor)` runs when the reader opens
   Discussione.

`url` is the same detail URL. `page` starts at 1. `cursor` is the value
you returned on the previous page, or `null` on page 1.

### Return value

```javascript
{
  posts: [ /* posts */ ],
  hasNextPage: true,
  cursor: "page-2",   // optional
  page: 1,            // optional
  totalPages: 12      // optional, used by Vai a pagina
}
```

Each post:

| Field | Type | Notes |
| --- | --- | --- |
| `id` | string | Stable. Used for last-read position and new-post marks. |
| `author` | string | |
| `avatar` | string | Optional image URL. |
| `date` | string | Shown as returned. |
| `text` | string | Plain text. Used when `blocks` is empty. |
| `html` | string | Optional HTML, rendered when `blocks` is empty. |
| `blocks` | array | Optional ordered list. See below. |
| `attachments` | array | `{ url, name, mime, size }`. |
| `url` | string | Permalink. **Copia link** copies this. |
| `error` | string | Same values as an episode row. The post shows a placeholder and **Riprova**. |

### Blocks

Each block has `type`: `text`, `quote`, `image`, `video`, `link`,
`spoiler`, or `embed`.

- `text`: `text` or `html`
- `quote`: `author`, `text` or `html`, optional nested `blocks`
- `image`: `url`
- `video`: `url` — must be the **same URL** as the episode / `getVideoList`
  `originalUrl` for that video, so playback and watch history stay one row
- `link`: `url`, optional `title`
- `spoiler`: `text` or nested `blocks`, hidden until the reader opens it
- `embed`: `url`, optional `title`. The app opens the URL outside a web
  view. There is no visible WebView.

A post with a `video` block, or an attachment whose `mime` starts with
`video`, is kept by **Solo messaggi con video**.

### History

Forum read position is stored per extension and thread, apart from episode
history. Playing a video from a post uses the normal player and the normal
video history, keyed by that shared URL.

### Example

```javascript
async getDetail(url) {
  return {
    name: "Thread title",
    link: url,
    imageUrl: "",
    hasDiscussion: true,
    episodes: [
      { id: "ep-1", name: "Clip", url: url + "/video/1", kind: "video" }
    ]
  };
}

async getForumPosts(url, page, cursor) {
  return {
    posts: [
      {
        id: "1001",
        author: "Ada",
        avatar: "https://example.com/ada.png",
        date: "1710000000000",
        text: "Look at this",
        url: url + "#1001",
        blocks: [
          { type: "text", text: "Look at this" },
          { type: "quote", author: "Bob", text: "Earlier note" },
          { type: "video", url: url + "/video/1", title: "Clip" }
        ]
      }
    ],
    hasNextPage: page < 3,
    cursor: String(page + 1),
    page: page,
    totalPages: 3
  };
}
```

## 17. Novità facoltative di Mangayomi 0.9.98+139 (API 4)

I metodi già esistenti conservano la stessa firma. La presenza di `mangayomi`
e la capacità specifica vanno controllate prima dell'uso. Sulla 138 o sulla
TV, se manca la capacità, continuare a restituire il risultato classico.

```javascript
function disponibile(nome) {
  return typeof mangayomi !== "undefined" && mangayomi &&
    typeof mangayomi.has === "function" && mangayomi.has(nome);
}
```

### Elenchi e verifica del sito

`getFilterList(context)` può essere asincrono. Il foglio mostra le opzioni già
note mentre aggiorna le dipendenze. `context.filters` è una copia delle scelte:
modificarla non equivale ad applicare il filtro. **Applica** avvia una ricerca
senza aspettare il salvataggio. Un errore reale va segnalato, non convertito in
una lista vuota. Una copertina mancante su una fonte con `getForumPosts` non
provoca il caricamento dell'intera discussione: usare `getCover` se disponibile.

`browserVerification` indica la gestione di una verifica esplicita da parte
dell'app, non la garanzia che il sito consenta l'accesso. Il controllo non si
identifica con un generico 403. Se il sito richiede un intervento, segnalare
`NEEDS_USER_VERIFICATION` seguito dall'indirizzo HTTPS della pagina di verifica
sull'origine dichiarata in `baseUrl` o `apiUrl`, senza segreti. Per una richiesta
in primo piano l'utente può aprire il sito e completare personalmente la verifica.
Alla chiusura l'app ripete la chiamata una volta, anche a cookie invariati.
Un altro rifiuto resta visibile. Niente avvisi generati da immagini o filtri
caricati in secondo piano. Non registrare cookie, credenziali o URL firmati.

### Video a pagine e ripresa

`getEpisodes(url, page, cursor)` usa ancora tre argomenti posizionali. Se è
assente o restituisce `null`, valgono gli episodi di `getDetail`. Se
`episodesAutoContinue` è presente, è possibile includere direttamente la prima
pagina in **`getDetail(url).episodePage`**: in tal caso l'app non richiama
`getEpisodes` per quella pagina. Non includere una seconda copia degli episodi.

```javascript
{
  episodes: [{id: "v-38", name: "Video 38", url: "/video/38", dateUpload: "1710000000000"}],
  cursor: "prossima-pagina",
  hasNextPage: true,
  partial: true,
  pagesDone: 2,
  pagesTotal: 12,
  autoContinue: true,
  nextDelayMs: 5000,
  oldestFirst: false
}
```

- Con `autoContinue: true` l'app chiede una sola pagina alla volta finché
  `hasNextPage` è vero e la scheda Video è visibile in primo piano. L'attesa
  `nextDelayMs` parte dopo il completamento: predefinita 1500 ms, da 0 a 60000.
  Le altre fonti mantengono il caricamento manuale. Pausa, Discussione, lettore
  e passaggio in secondo piano sospendono le richieste successive.
- Il cursore è una stringa opaca: deve avanzare anche se una pagina leggibile
  non contiene video. In caso di errore lanciare un'eccezione; se sono disponibili
  alcune righe valide si può restituire anche `pageError` con un messaggio in
  italiano. L'app salva le righe valide, conserva il punto precedente e propone
  **Riprova**. Non includere nel cursore URL firmati o dati di accesso.
- Pull to refresh of a partially loaded library entry calls
  `getEpisodes(url, 1, null)` once, with no cursor. The extension returns only
  the new rows. The app merges them by stable `id` or URL and does not drop
  stored episodes. The saved continuation cursor, `pagesDone`, and `pagesTotal`
  stay unchanged. The extension replaces that cursor only by returning
  `resumeCursor`, and then also the updated `hasNextPage`, `pagesDone`, and
  `pagesTotal`. Later pages still use the third argument, `cursor`.
- Reopening a library entry continues from the saved cursor. Only library
  entries keep automatic resume without expiry. Other entries keep it for one
  hour from the start of reading. An expired cursor does not delete history or
  stored episodes.
- `getEpisodes` stays positional: `(url, page, cursor)`. The app does not pass
  a request object.
- Capability `isInLibrary`: `mangayomi.has("isInLibrary")` and
  `this.hasApi("isInLibrary")` are true in this build.
  `mangayomi.isInLibrary(url)` returns whether this source URL is saved in the
  library. Use the URL as received, before normalizing it. The call cannot read
  another entry or source. An older app has neither the flag nor the helper.
- Con `episodeResume`, **`mangayomi.episodeResume(url)`** restituisce, dentro
  `getDetail`, il cursore di ripresa per la stessa voce o `null`. In `getEpisodes`
  usare il terzo argomento.
- Restituire un `id` stabile e la stessa `url` dei blocchi video. `dateUpload`
  è un numero di millisecondi come stringa; `oldestFirst` inverte l'ordine
  cronologico del caricamento progressivo quando l'utente lo richiede.

### Discussione

Con `forumCursor` la prima chiamata `getForumPosts(url, 1, null)` può restituire
l'ultima pagina. `page` nella risposta è il numero reale; `totalPages` è il
totale. Con `hasNextPage` vero, `cursor` numerico indica la pagina da leggere
anche in ordine decrescente. Un salto esplicito alla prima pagina passa `1` e
la stringa `"1"`, non `null`. Se non ci sono messaggi visibili ma restano pagine,
restituire comunque il cursore successivo. Per un blocco `video` usare `url`,
`episodeId`, `title` e, se c'è, `thumbnailUrl`. Nessuna richiesta preventiva
per ogni messaggio. Le versioni precedenti mantengono la loro numerazione.

## 18. Novità facoltative di Mangayomi 0.9.98+140 (API 4)

Prima di usare un campo nuovo controllare la presenza di `mangayomi`, il flag
con `mangayomi.has(nome)` e la build. Le estensioni non devono dedurre da un
flag l'identità di una sorgente: i casi sotto sono circoscritti alle sorgenti
indicate e non permettono di chiamare estensioni arbitrarie.

- **`forumPreviews` (SimpCity).** Un blocco `photo` ha `url` della pagina
  e, se già disponibile, `thumbnailUrl`. Foto vicine restano nella stessa
  griglia. Se manca una miniatura, `getThumbnail(url)` può restituire l'URL
  dell'immagine o `null`. Per un video passare a entrambe le schede lo stesso
  URL di episodio e lo stesso identificativo, senza riciclare la copertina
  generica come miniatura. L'app riunisce le richieste uguali e ne esegue al
  massimo due alla volta, con priorità bassa. Gli altri blocchi non cambiano.
- **`forumFolders` (SimpCity).** Nella scheda Video una riga `kind: "folder"`
  e nella discussione un blocco `type: "folder"` possono riferirsi alla stessa
  cartella pubblica di Gofile. Serve l'URL canonico HTTPS della cartella,
  senza parametri. Solo al tocco viene aperta la corrispondente pagina della
  sorgente Gofile installata, con la sua sessione. Le cartelle non sono video.
- **`albumPhotos` (Gofile).** Per un album Bunkr aperto e controllato, privo
  di video ed episodi, `getDetail` può restituire `kind: "album"`,
  `videoCount: 0`, `imageCount` e `albumPhotos` (lista di URL HTTPS delle
  anteprime). L'app visualizza fino a 2.000 anteprime in ordine e le carica
  scorrendo. Gli URL rimangono in memoria, non tra gli episodi. Non usare una
  lista parziale per concludere che un album non contenga video.

Il selettore JavaScript `selectFirst` può restituire un oggetto con
`outerHtml` vuoto quando non c'è corrispondenza. Controllare anche questo caso.
Per una verifica interattiva lasciare che l'app gestisca l'interazione richiesta
dal sito. Non ritentare i moduli o forzare altri controlli dall'estensione.

## 19. Novità facoltative di Mangayomi 0.9.98+141 (API 4)

Continuare a controllare `typeof mangayomi !== "undefined"` e la funzione
`mangayomi.has`. Non è sufficiente dichiarare un nome nel codice della fonte:
il motore autorizza le nuove funzioni solo per gli identificativi previsti.

- **Forum**: `forumMedia` è attivo per SimpCity e SocialMediaGirls. Restituire
  i messaggi di una pagina insieme, e `cursor` e `hasNextPage` soltanto se c'è
  un'altra pagina. L'app continua automaticamente quando lo spazio non è
  riempito o si arriva al fondo. Non anticipare tutte le pagine lato sorgente.
  Un blocco `photo` usa `url` per l'originale e `thumbnailUrl` per la griglia.
  Un blocco `video` condivide `url` e, se presente, `episodeId` con la scheda
  Video. I collegamenti che richiedono un intervento rimangono blocchi `link`.
- **Cartelle**: con `forumFolders` e `forumMedia`, una riga `kind: "folder"`
  o un blocco `type: "folder"` può aprire una cartella Gofile, un album Bunkr
  o un contenuto Pixeldrain. Usare l'URL pubblico originale, senza parametri.
  L'app lo convalida e passa solo il codice alla fonte Gofile installata, dopo
  un tocco. Se la foto è già nel post, compilare `thumbnailUrl` senza aprire la
  cartella. Non dichiarare come video il semplice indirizzo di una raccolta.
- **Galleria**: `albumReader` è disponibile per Gofile. Un album Bunkr completo
  di sole immagini può indicare in `albumPhotos` le pagine dei file. Quando occorre
  l'immagine, `getPageList(pagina)` restituisce il suo indirizzo e le eventuali
  intestazioni pubbliche. Non salvare collegamenti temporanei o elementi
  fittizi nella cronologia dei video. Sulle versioni precedenti restano le
  immagini di anteprima.
- **Asian**: per una scheda 98T senza episodi, `emptyEpisodesMessage` può
  indicare in italiano il motivo della lista vuota. Non sostituisce un errore
  di rete e non modifica la modalità di riproduzione scelta dall'utente.
- **HTTP**: uno stato di errore, una risposta JSON o l'identificativo del
  fornitore CDN non bastano da soli a indicare una verifica interattiva.
  Conservare gli errori della sorgente e non rilanciare in ciclo l'operazione
  dopo una verifica annullata, una limitazione o un accesso negato.
