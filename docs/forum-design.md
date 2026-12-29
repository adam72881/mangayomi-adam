# Forum mode

Forum support is implemented on the app side in build **0.9.98+136**.
The SimpCity extension is written separately. This file is a guide for
that work, not a second contract: the exact fields live in
[`docs/extension-hooks.md`](extension-hooks.md) section 16.

## What the reader sees

On an entry whose `getDetail` sets `hasDiscussion: true`, the detail page
shows **Video | Discussione**. Everything else on that page stays as it
was. Entries without the flag do not change.

Discussione is read-only. The main visible control is that segmented
switch. **Vai a pagina**, **Solo messaggi con video**, **Aggiorna**, and
**Traduci tutta la pagina** sit in the ⋯ menu. A long press on a post
offers **Vai al messaggio**, **Copia link**, **Apri video**, and
**Traduci**.

Opening the entry does not fetch posts. The first page loads when
Discussione is opened, so album and folder opens stay cheap.

## Extension hook

```javascript
async getForumPosts(url, page, cursor) {
  return {
    posts: [ /* see extension-hooks.md */ ],
    hasNextPage: false,
    cursor: "",
    page: page,
    totalPages: 1
  };
}
```

Guard with `mangayomi.has("forumPosts")`. Sessions, cookies, and login
stay those of the installed extension. The post cache is per extension.

A video URL in a post must match the episode URL / `getVideoList`
`originalUrl`. The existing player then writes the normal video history.

## Translation

Post translation uses Google ML Kit on the device. The source language is
detected automatically. The default target is Italian, and Settings ›
Traduzione can change it. Language packs download on first use, with size
and progress, and can be deleted from that screen. After the download,
translation works offline. **Mostra originale** restores the source text.

ML Kit's current on-device libraries need iOS 15.5. This build raises the
deployment target from 15.0 to 15.5 for that reason. The last CocoaPods
plugin line is `0.15.1`; `1.x` wants Swift Package Manager, which this
app keeps off.

## Limits

- iOS background time is short. A page load stops with the screen.
- There is no visible web view and no Picture-in-Picture.
- One missing post stays on that item, with **Riprova**.
- Nothing new is added to the global home.
