/// A Cloudflare challenge that the HTTP stack could not solve.
///
/// Thrown as an exception, never as a bare [String]. The JavaScript bridge
/// can then reject with `message` and `statusCode`.
class CloudflareChallengeException implements Exception {
  CloudflareChallengeException(
    this.message, {
    required this.statusCode,
    this.url,
  });

  final String message;
  final int statusCode;
  final String? url;

  @override
  String toString() => message;
}
