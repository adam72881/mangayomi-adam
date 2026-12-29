import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/http/cookie_jar.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/source_login_store.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Saved extension logins and per-site cookies. Read only when this screen opens.
class SavedLoginsScreen extends ConsumerStatefulWidget {
  const SavedLoginsScreen({super.key});

  @override
  ConsumerState<SavedLoginsScreen> createState() => _SavedLoginsScreenState();
}

class _SavedLoginsScreenState extends ConsumerState<SavedLoginsScreen> {
  List<Source> _sources = [];
  List<CookieSiteSummary> _sites = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final found = <Source>[];
    for (final source in sourceRepository.getAllOrInstalled(
      installedOnly: true,
    )) {
      final id = source.id;
      if (id == null) continue;
      final session = await sourceLoginStore.readSession(id);
      final credentials = await sourceLoginStore.readCredentials(id);
      if (session != null || (credentials != null && credentials.isNotEmpty)) {
        found.add(source);
      }
    }
    await MClient.ensureCookieJar();
    if (!mounted) return;
    setState(() {
      _sources = found;
      _sites = cookieJar.sites();
      _loading = false;
    });
  }

  Future<void> _logout(Source source) async {
    final confirmed = await showShioriConfirm(
      context,
      title: 'Uscire da ${source.name ?? 'questo sito'}?',
      message:
          'Le credenziali e la sessione di questo sito verranno cancellate.',
      confirmLabel: 'Esci',
    );
    if (!confirmed) return;
    await logoutSource(source);
    await _load();
  }

  Future<void> _logoutAll() async {
    final confirmed = await showShioriConfirm(
      context,
      title: 'Uscire da tutti i siti?',
      message: 'Tutti gli accessi salvati verranno cancellati.',
      confirmLabel: 'Esci da tutti',
      destructive: true,
    );
    if (!confirmed) return;
    for (final source in List<Source>.of(_sources)) {
      await logoutSource(source);
    }
    await _load();
  }

  Future<void> _clearSite(CookieSiteSummary site) async {
    final confirmed = await showShioriConfirm(
      context,
      title: 'Cancellare ${site.host}?',
      message: 'I cookie salvati per questo sito verranno cancellati.',
      confirmLabel: 'Cancella',
      destructive: true,
    );
    if (!confirmed) return;
    await MClient.deleteAllCookies('https://${site.host}/');
    await _load();
  }

  String _expiryLabel(CookieSiteSummary site) {
    final expiry = site.expiresMs;
    if (expiry == null) return 'Sessione · ${site.cookieCount} cookie';
    final date = DateTime.fromMillisecondsSinceEpoch(expiry).toLocal();
    final stamp =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return 'Scade $stamp · ${site.cookieCount} cookie';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Accessi salvati')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: pageInsets(context),
              children: [
                if (_sources.isEmpty && _sites.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(ShioriSpace.s16),
                    child: Text('Nessun accesso salvato.'),
                  ),
                for (final source in _sources)
                  ShioriSettingRow(
                    icon: Symbols.login_rounded,
                    title: source.name ?? '',
                    subtitle: 'Tocca per uscire',
                    onTap: () => _logout(source),
                  ),
                if (_sources.isNotEmpty)
                  ShioriSettingRow(
                    icon: Symbols.logout_rounded,
                    title: 'Esci da tutti i siti',
                    destructive: true,
                    onTap: _logoutAll,
                  ),
                if (_sites.isNotEmpty)
                  ShioriSettingsGroup(
                    title: 'Sessioni dei siti',
                    children: [
                      for (final site in _sites)
                        ShioriSettingRow(
                          icon: Symbols.cookie_rounded,
                          title: site.host,
                          subtitle: _expiryLabel(site),
                          trailing: ShioriButton.quiet(
                            label: 'Cancella',
                            onPressed: () => _clearSite(site),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
    );
  }
}
