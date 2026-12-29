# Extension developer documentation

Minimum app version: **0.9.98**. API version: **4**.

These APIs are optional. An extension written for upstream Mangayomi 0.9.97
keeps working. Extra arguments are ignored by an older function signature.
JavaScript sources use `DefaultExtension`.

This app differs from upstream Mangayomi in these ways:

- Popular and Latest receive the current filters.
- Episodes can arrive one page at a time.
- Home sections, related titles, cache, login, and capability flags are available.
- Photo entries inside folders are hidden. Covers are not.
- The reader has no manual web view button. The hidden web view still solves
  Cloudflare checks.
- iOS does not enter Picture-in-Picture.

## Capabilities

```javascript
mangayomi.apiVersion; // 4
mangayomi.appVersion; // "0.9.98"
mangayomi.os;         // "ios", "android", ...
mangayomi.has("episodes");
```

Flags: `polyfills`, `http`, `filtersOnLists`, `episodes`, `webview`,
`homeSections`, `cache`, `imageHeaders`, `login`, `related`,
`partialEpisodes`, `stableEpisodeIds`, `dependentFilters`.

`webview` means the hidden engine used by `evaluateJavascriptViaWebview` and
`waitForWebView`. It does not mean a visible browser button.

## Login

```javascript
supportsLogin() { return true; }
getLoginFields() {
  return [
    { key: "username", label: "Username", type: "text" },
    { key: "password", label: "Password", type: "password" },
    { key: "otp", label: "2FA", type: "otp", optional: true }
  ];
}
async login(fields) {
  return { cookies: "session=...", headers: { Authorization: "Bearer ..." } };
}
async logout() {}
```

Throw an error containing `NOT_LOGGED_IN` when the session expired. The app
logs in again once with the stored fields.

Cookies and headers returned by `login` are attached to later requests.
`getHeaders` and `getImageHeaders(url)` can add more.

## Lists and filters

```javascript
getFilterList(context) {
  // context is optional. Return the same filter objects search() already uses.
  // A filter may set dependsOn and showWhen.
  return [
    { type_name: "SelectFilter", name: "Tipo", state: 0, values: [{ type_name: "SelectOption", name: "Anime", value: "anime" }] },
    { type_name: "GroupFilter", name: "Generi", state: [] },
    { type_name: "SelectFilter", name: "Stato", dependsOn: "Tipo", showWhen: "0", state: 0, values: [] }
  ];
}
async getPopular(page, filters) { return { list: [], hasNextPage: false }; }
async getLatestUpdates(page, filters) { return { list: [], hasNextPage: false }; }
async search(query, page, filters) { return { list: [], hasNextPage: false }; }
```

`getPopular(page)` and `getLatestUpdates(page)` still work. The app saves the
last applied selections for that extension.

Group filters are the multi-select control. They already existed in 0.9.97.

## Home sections

Shown on the extension browse page, not on the app home.

```javascript
async getHomeSections() {
  return [{ id: "top", title: "In evidenza", layout: "carousel", icon: "" }];
}
async getSection(sectionId, page, filters) {
  return { id: sectionId, title: "In evidenza", layout: "grid", items: [], hasNextPage: false };
}
```

`layout` is `carousel` or `grid`. If `getHomeSections` is absent, the page
keeps Popular and Latest.

## Episodes, partial loads, stable ids

```javascript
async getEpisodes(url, page, cursor) {
  return {
    episodes: [{
      id: "ep-1",
      name: "Episode 1",
      url: "/e/1",
      duration: "24 min",
      resolution: "1080p",
      downloadSize: "300 MB",
      format: "mp4",
      author: "Studio",
      dateUpload: "1710000000000",
      thumbnailUrl: "https://cdn.example/1.jpg"
    }],
    hasNextPage: true,
    cursor: "2",
    partial: true,
    pagesDone: 1,
    pagesTotal: 4
  };
}
```

The first page is shown immediately. **Carica altri** and scrolling load the
next page. Duplicate URLs are skipped. A partial response never deletes
episodes already stored. **Continua caricamento** asks for the next cursor.

If `id` is present, history and watched state use it. Otherwise the current
URL key is used. Existing library rows keep their URL match.

An episode may set `error` to `deleted`, `unavailable`, `unreachable`,
`session`, `unauthorized`, `rateLimited`, `notLoaded`, or `unsupported`.
The row shows **Riprova** for that item only.

## Related titles

```javascript
async getRelated(url) {
  return [{ name: "Other title", link: "/t/2", imageUrl: "https://cdn.example/2.jpg" }];
}
```

Tapping a genre or **Altro di questo autore** searches that text in the same
source. There is no profile-follow feature.

## Folders and photos

`kind` may be `profile`, `album`, `live`, `folder`, or `category`.
`mediaType` may be `video` or `image`. `videoCount` and `imageCount` are optional.

The app filters the list already returned. It does not fetch subfolders to
decide. A folder is hidden up front only when `videoCount` is 0 and
`imageCount` is above 0.

## Covers and images

```javascript
getImageHeaders(url) { return { Referer: this.source.baseUrl }; }
async getCover(url) { return "data:image/jpeg;base64,..."; }
async getThumbnail(url) { return "https://cdn.example/thumb.jpg"; }
```

A cover or episode thumbnail may be an `https` URL or a `data:image` URL.
The app stores data-image bytes with the library entry. Lists decode images
lazily.

## Settings

```javascript
getSourcePreferences() { return []; }
onPreferenceChanged(key, value) {}
async onPreferenceAction(key) {}
refreshPreferences() { return this.getSourcePreferences(); }
```

## Cache

```javascript
mangayomi.cache.set("key", "value", 60000);
mangayomi.cache.get("key");
mangayomi.cache.remove("key");
mangayomi.cache.clear();
```

## iOS limits

- Background time is short. Do not assume a long load continues after the app
  leaves the screen.
- Picture-in-Picture is off.
- The hidden web view is only for Cloudflare and for scripts the extension
  already calls. Do not depend on a visible web view.

## Complete example

```javascript
const mangayomiSources = [{
  name: "Example",
  lang: "it",
  baseUrl: "https://example.com",
  apiUrl: "",
  iconUrl: "",
  typeSource: "single",
  itemType: 1,
  version: "1.0.0",
  pkgPath: "example.js"
}];

class DefaultExtension extends MProvider {
  get supportsLatest() { return true; }
  getHeaders(url) { return { Referer: this.source.baseUrl }; }
  getFilterList() {
    return [{ type_name: "TextFilter", name: "Anno", state: "" }];
  }
  async getPopular(page, filters) {
    return { list: [{ name: "Title", link: "/t/1", imageUrl: "" }], hasNextPage: false };
  }
  async getLatestUpdates(page, filters) {
    return this.getPopular(page, filters);
  }
  async search(query, page, filters) {
    return { list: [], hasNextPage: false };
  }
  async getDetail(url) {
    return { name: "Title", link: url, episodes: [] };
  }
  async getEpisodes(url, page, cursor) {
    return {
      episodes: [{ id: "1", name: "Episode 1", url: url + "/1" }],
      hasNextPage: false,
      partial: false
    };
  }
  async getVideoList(url) {
    return [{ url: "https://example.com/v.mp4", originalUrl: url, quality: "720p" }];
  }
}
```

## Network retry

The app retries a timeout, HTTP 429, or HTTP 5xx up to three times. A
successful first response is returned immediately. `Retry-After` is honored.

## Torrent status

When playback resolved a magnet or torrent info hash, the player shows peers,
speed, buffer percent, and the file count. Normal HTTP videos do not show it.

## Nested folders

A folder, album, or category row opens another page of the same kind. The app
loads that page only when it is opened. Photo rows are removed from the page
already returned.

## Settings import and export

Export writes the preference list as JSON. Import accepts that same JSON and
asks before overwriting the current settings.

## Diagnosis upload

The app can send a redacted report to a private GitHub repository. The user
enters the repository name and a token in Diagnosi. The default repository
name is `adam72881/mangayomi-diagnostics`. The repository is not created by
the app. The token needs permission to write contents of that private repo
and is stored in the keychain.
