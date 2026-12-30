import 'package:mangayomi/modules/manga/detail/forum/translation_download.dart';
import 'package:mangayomi/services/translation/mlkit_translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_manager.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class TranslationScreen extends StatefulWidget {
  const TranslationScreen({super.key, this.manager});
  final TranslationPackManager? manager;

  @override
  State<TranslationScreen> createState() => _TranslationScreenState();
}

class _TranslationScreenState extends State<TranslationScreen> {
  List<TranslationPack> _packs = const [];
  bool _loading = true;
  bool _failed = false;
  int _revision = 0;
  late final TranslationPackManager _manager =
      widget.manager ?? translationPackManager();

  @override
  void initState() {
    super.initState();
    _manager.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _manager.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final revision = ++_revision;
    try {
      await _manager.prefs.load();
      final packs = await _manager.downloadedPacks();
      if (!mounted || revision != _revision) return;
      setState(() {
        _packs = packs;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _choose() async {
    final installed = _packs.map((pack) => pack.code).toSet();
    final code = await showShioriChoice<String>(
      context,
      title: 'Scarica una lingua',
      searchHint: 'Cerca lingua',
      options: [
        for (final language in translationLanguages)
          if (!installed.contains(language.$1))
            ShioriChoice(
              language.$1,
              language.$2,
              subtitle: _manager.isDownloading(language.$1)
                  ? 'Download in corso'
                  : 'Circa ${formatPackSize(translationPackBytes(language.$1))}',
            ),
      ],
    );
    if (!mounted || code == null) return;
    await downloadTranslationPacks(context, [code], manager: _manager);
  }

  Future<void> _delete(TranslationPack pack) async {
    final confirmed = await showShioriConfirm(
      context,
      title: 'Elimina pacchetto',
      message: '${pack.name} verrà rimosso da questo dispositivo.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await _manager.deletePack(pack.code);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossibile eliminare il pacchetto.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Traduzione')),
      body: _loading
          ? const Center(child: ShioriLoading())
          : ListView(
              padding: pageInsets(context),
              children: [
                ShioriSettingsGroup(
                  title: 'Lingua',
                  footer: 'La traduzione avviene sul dispositivo. Scarica le lingue qui o al primo uso.',
                  children: [
                    ShioriValueRow<String>(
                      title: 'Lingua di destinazione',
                      value: _manager.prefs.targetLanguage,
                      searchHint: 'Cerca lingua',
                      options: [
                        for (final language in translationLanguages)
                          ShioriChoice(language.$1, language.$2),
                      ],
                      onChanged: (code) async {
                        await _manager.prefs.setTargetLanguage(code);
                        if (mounted) setState(() {});
                      },
                    ),
                    if (!_failed && _packs.length < translationLanguages.length)
                      ShioriSettingRow(
                        title: 'Scarica una lingua',
                        icon: Symbols.download_rounded,
                        onTap: _choose,
                      ),
                    for (final code in _manager.activeDownloads)
                      ShioriSettingRow(
                        title: translationLanguageName(code),
                        subtitle: 'Download in corso',
                        trailing: const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        onTap: () => downloadTranslationPacks(context, [
                          code,
                        ], manager: _manager),
                      ),
                  ],
                ),
                ShioriSettingsGroup(
                  title: 'Pacchetti scaricati',
                  children: [
                    if (_failed)
                      ShioriSettingRow(
                        title: 'Impossibile leggere i pacchetti',
                        subtitle: 'Tocca per riprovare',
                        onTap: _reload,
                      )
                    else if (_packs.isEmpty)
                      const ShioriSettingRow(
                        title: 'Nessun pacchetto scaricato',
                      )
                    else
                      for (final pack in _packs)
                        ShioriSettingRow(
                          title: pack.name,
                          subtitle: 'Circa ${formatPackSize(pack.bytes)}',
                          icon: Symbols.delete_rounded,
                          onTap: () => _delete(pack),
                        ),
                  ],
                ),
              ],
            ),
    );
  }
}
