/// Cookie and Cloudflare clearance sharing across a site and its subdomains.
library;
///
/// `api.iwara.tv` and `www.iwara.tv` are different hosts, but Cloudflare sets
/// `cf_clearance` on `.iwara.tv`. A solve on the site origin must therefore
/// be reused for the JSON API, and the User-Agent from that solve must go
/// with it.

const _multiPartSuffixes = {
  'co.uk',
  'org.uk',
  'ac.uk',
  'gov.uk',
  'com.au',
  'net.au',
  'org.au',
  'co.jp',
  'com.br',
  'com.tr',
  'co.nz',
  'co.za',
};

/// The registrable domain (`iwara.tv` for `api.iwara.tv`).
String registrableDomain(String host) {
  final cleaned = host.trim().toLowerCase().replaceAll(RegExp(r'\.$'), '');
  if (cleaned.isEmpty) return cleaned;
  final parts = cleaned.split('.').where((part) => part.isNotEmpty).toList();
  if (parts.length <= 2) return cleaned;
  final suffix = parts.sublist(parts.length - 2).join('.');
  if (_multiPartSuffixes.contains(suffix) && parts.length >= 3) {
    return parts.sublist(parts.length - 3).join('.');
  }
  return suffix;
}

/// True when two hosts should share stored cookies and Cloudflare clearance.
bool hostsShareClearance(String a, String b) {
  final left = a.trim().toLowerCase();
  final right = b.trim().toLowerCase();
  if (left.isEmpty || right.isEmpty) return false;
  if (left == right) return true;
  if (left.endsWith('.$right') || right.endsWith('.$left')) return true;
  return registrableDomain(left) == registrableDomain(right);
}

/// URL the hidden engine should open to solve a challenge for [challengedUrl].
///
/// JSON API hosts (`api.iwara.tv`) often cannot complete a browser challenge.
/// Solve on the extension [sourceBaseUrl] when it shares the registrable
/// domain, otherwise on `www.` plus that domain.
String cloudflareSolveUrl(String challengedUrl, {String? sourceBaseUrl}) {
  final uri = Uri.tryParse(challengedUrl);
  if (uri == null || uri.host.isEmpty) return challengedUrl;
  final host = uri.host.toLowerCase();
  final apiHost = host.startsWith('api.') || host.startsWith('api-');
  if (!apiHost) return challengedUrl;

  final base = sourceBaseUrl?.trim() ?? '';
  if (base.isNotEmpty) {
    final baseUri = Uri.tryParse(base);
    if (baseUri != null &&
        baseUri.host.isNotEmpty &&
        hostsShareClearance(baseUri.host, host) &&
        !baseUri.host.toLowerCase().startsWith('api.') &&
        !baseUri.host.toLowerCase().startsWith('api-')) {
      final scheme = baseUri.scheme.isEmpty ? uri.scheme : baseUri.scheme;
      return Uri(
        scheme: scheme.isEmpty ? 'https' : scheme,
        host: baseUri.host,
        path: '/',
      ).toString();
    }
  }

  final scheme = uri.scheme.isEmpty ? 'https' : uri.scheme;
  final siteHost = host.startsWith('api.')
      ? 'www.${host.substring(4)}'
      : 'www.${registrableDomain(host)}';
  return '$scheme://$siteHost/';
}
