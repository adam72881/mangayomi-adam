# Extension hooks

These hooks are optional. An extension that does not define them keeps working
as before. JavaScript sources use the same `DefaultExtension` class.

## Login

A source can declare a native login form. The app does not open a web view for
that login.

```javascript
supportsLogin() {
  return true;
}

getLoginFields() {
  return [
    { key: "username", label: "Username or email", type: "text" },
    { key: "password", label: "Password", type: "password" },
    { key: "otp", label: "2FA code", type: "otp", optional: true },
  ];
}

async login(fields) {
  // fields is an object keyed by the field keys above.
  // Perform the site login and return the session.
  return {
    cookies: "session=...",
    headers: { Authorization: "Bearer ..." },
    tokens: { "X-Api-Token": "..." },
  };
}

async logout() {
  // Optional. Clear any site session the extension keeps itself.
}
```

`type` may be `text`, `email`, `password`, or `otp`. The app stores the entered
fields and the returned session in platform secure storage, and attaches the
session cookies and headers to that source's later requests.

If a later call cannot continue because the session expired, throw an error
whose message contains `NOT_LOGGED_IN`. The app logs in again with the stored
fields and retries that call once.

The source settings screen shows **Login** and **Logout** when
`supportsLogin()` returns true. A source that does not declare this hook can
still be opened in the web view, which is the previous login path.

## Lists, episodes, and the web view

These hooks are optional. A source that leaves them out keeps the previous
calls.

```javascript
// filters is the same list search() already receives. A source that only
// declares getPopular(page) still works: the extra argument is ignored.
async getPopular(page, filters) { ... }
async getLatestUpdates(page, filters) { ... }

// Return one page. The app keeps episodes already loaded and skips a URL
// it already stored, so library progress is left intact.
async getEpisodes(url, page, cursor) {
  return { episodes: [{ name: "Episode 1", url: "/e/1" }], hasNextPage: true, cursor: "2" };
}

// Page the in-app web view should open.
getWebViewUrl(url) {
  return url;
}

// Opens url and resolves when selector is in the page, or when time seconds pass.
await waitForWebView(url, headers, "video", 20);
```

Tapping an author or a genre searches that text in the same source.

## Optional advanced APIs

```javascript
async getHomeSections() {
  return [{ id: "top", title: "In evidenza", layout: "carousel", items: [] }];
}
async getSection(id, page) {
  return { id, title: id, layout: "grid", items: [], hasNextPage: false };
}

mangayomi.cache.set("key", "value", 60000);
mangayomi.cache.get("key");
mangayomi.has("cache"); // also apiVersion, appVersion, os

getImageHeaders(url) { return { Referer: this.source.baseUrl }; }
// A cover may be a data:image URL. The app stores the bytes with the library entry.

onPreferenceChanged(key, value) {}
async onPreferenceAction(key) {}
refreshPreferences() { return this.getSourcePreferences(); }
```

`layout` may be `grid`, `list`, or `carousel`. A source that does not define
`getHomeSections` keeps Popular and Latest.

## Folders, albums, and photos

A list item or chapter may set `kind` to `profile`, `album`, `live`, `folder`,
or `category`, and `mediaType` to `video` or `image`. `videoCount` and
`imageCount` are optional.

The app drops photo entries from the list the extension already returned. It
does not fetch anything else and does not open subfolders to decide. A folder
is hidden before it is opened only when `videoCount` is 0 and `imageCount` is
above 0. Otherwise the folder stays visible and is hidden after it is opened
if that page contains no video. Covers, thumbnails, and posters are unchanged.

## Covers, video links, and errors

No new hook is required for these:

- A list item with an empty `imageUrl` gets its cover from the existing
  `getDetail` call.
- If a video URL fails to start, the app calls `getVideoList` once more.
- `getVideoList` may return several servers or qualities. The player lists all
  of them.
