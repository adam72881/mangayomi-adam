import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SideInstaller link percent-encodes the IPA URL', () {
    const ipa =
        'https://github.com/adam72881/mangayomi-adam-releases/releases/download/v0.9.98/Mangayomi-0.9.98.ipa';
    final link =
        'https://sideinstaller.net/open.html?url=${Uri.encodeComponent(ipa)}';
    expect(link, contains('https%3A%2F%2Fgithub.com'));
    expect(Uri.parse(link).queryParameters['url'], ipa);
  });
}
