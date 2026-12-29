/// Filters currently applied to a source's Popular or Latest list.
///
/// Kept outside the Riverpod family so a list of filter objects does not have
/// to take part in provider equality. The home screen sets this before it
/// asks for a page, and clears it when the reader leaves that list.
final activeListingFilters = <int, List<dynamic>>{};
