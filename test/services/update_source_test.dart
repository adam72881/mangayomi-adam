import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';

void main() {
  test('Controlla aggiornamenti e Aggiorna puntano allo stesso archivio', () {
    expect(
      iosSourceUrl,
      'https://raw.githubusercontent.com/adam72881/mangayomi-adam/releases/apps.json',
    );
    const ipa =
        'https://github.com/adam72881/mangayomi-adam/releases/download/ios-0.9.98-141/Mangayomi-0.9.98-141.ipa';
    final link = sideInstallerLink(ipa);
    expect(link.host, 'sideinstaller.net');
    expect(link.toString(), contains('https%3A%2F%2Fgithub.com'));
    expect(link.queryParameters['url'], ipa);
    expect(
      releaseIsNewer(
        remoteVersion: '0.9.98',
        remoteBuild: '141',
        localVersion: '0.9.98',
        localBuild: '140',
      ),
      isTrue,
    );
    expect(
      releaseIsNewer(
        remoteVersion: '0.9.98',
        remoteBuild: '141',
        localVersion: '0.9.98',
        localBuild: '141',
      ),
      isFalse,
    );
  });
}
