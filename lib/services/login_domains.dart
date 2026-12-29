/// Hosts that may receive a source login session.
///
/// The source host and its subdomains are allowed. Extra hosts come only
/// from the extension. A CDN or image host is not allowed unless declared.
bool loginSessionAllowedForHost(
  String requestHost, {
  required String? sourceBaseUrl,
  List<String> allowedLoginDomains = const [],
}) {
  final host = requestHost.trim().toLowerCase();
  if (host.isEmpty) return false;
  final allowed = <String>{
    ..._hostOf(sourceBaseUrl),
    for (final domain in allowedLoginDomains) ..._hostOf(domain),
  };
  for (final candidate in allowed) {
    if (host == candidate || host.endsWith('.$candidate')) return true;
  }
  return false;
}

Set<String> _hostOf(String? value) {
  final raw = value?.trim() ?? '';
  if (raw.isEmpty) return {};
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  final host = uri?.host.trim().toLowerCase() ?? '';
  if (host.isEmpty) return {};
  return {host};
}

/// Domains an extension declared on the login result or on the source.
List<String> declaredLoginDomains(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if ('$item'.trim().isNotEmpty) '$item'.trim(),
  ];
}
