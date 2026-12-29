# Forum design proposal

This is a design only. Forums are not implemented in this version.

A forum extension reuses nested folders, progressive loading, and partial
updates. The app does not add a separate forum engine.

## Shape

1. `getHomeSections` or Popular returns forum sections.
2. Opening a section calls `getSection(id, page, filters)` and shows threads.
3. A thread is a folder. `getEpisodes(url, page, cursor)` returns one page of
   posts. The first page is shown immediately.
4. A post may contain an album. Opening it uses the same nested folder page.
   Photo entries stay hidden. Covers stay visible.
5. `partial: true` with `pagesDone`, `pagesTotal`, and `cursor` means the app
   keeps posts already stored and offers **Continua caricamento**.
6. A followed thread is a normal library favorite. No separate follow model.
7. A new-post indicator compares the latest post id, or the latest URL when no
   id is given, with the last seen value in history.
8. Resume opens the last page stored in history for that thread.

## Limits

- iOS background time is short. A paused load stops requesting the next page.
- The hidden Cloudflare web view stays available to the engine. The reader
  does not get a manual web view button.
- One extension failure stays on that item, with **Riprova**.
