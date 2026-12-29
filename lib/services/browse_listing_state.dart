/// Page cursor for a browse listing.
///
/// A new filter or search starts again at page 1 with more pages allowed.
/// A failed later page keeps the items already loaded and can be retried
/// without advancing the cursor.
class BrowseListingState {
  int page = 1;
  bool hasNextPage = true;
  bool loadingMore = false;
  String? loadMoreError;

  void resetForNewQuery() {
    page = 1;
    hasNextPage = true;
    loadingMore = false;
    loadMoreError = null;
  }

  void beginLoadMore() {
    loadingMore = true;
    loadMoreError = null;
  }

  /// The page that the next load-more request must ask for.
  int get nextPage => page + 1;

  void finishLoadMore({required bool hasNextPage}) {
    page += 1;
    this.hasNextPage = hasNextPage;
    loadingMore = false;
    loadMoreError = null;
  }

  void failLoadMore(String message) {
    loadingMore = false;
    loadMoreError = message;
  }
}
