import 'package:mangayomi/services/translation/mlkit_translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_manager.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:mangayomi/services/translation/translation_prefs_store.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class TranslationScreen extends StatefulWidget {
  const TranslationScreen({super.key});

  @override
  State<TranslationScreen> createState() => _TranslationScreenState();
}

class _TranslationScreenState extends State<TranslationScreen> {
  List<TranslationPack> _packs = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    await translationPrefsStore.load();
    final packs = await translationPackManager().downloadedPacks();
    if (!mounted) return;
    setState(() {
      _packs = packs;
      _loading = false;
    });
  }

  Future<void> _delete(TranslationPack pack) async {
    final confirmed = await showShioriConfirm(
      context,
      title: 'Elimina pacchetto',
      message:
          '${pack.name} (${formatPackSize(pack.bytes)}) verrà rimosso da questo dispositivo.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!confirmed) return;
    await translationPackManager().deletePack(pack.code);
    await _reload();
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
                  footer: 'La traduzione avviene sul dispositivo. I pacchetti si scaricano al primo uso.',
                  children: [
                    ShioriValueRow<String>(
                      title: 'Lingua di destinazione',
                      value: translationPrefsStore.targetLanguage,
                      searchHint: 'Cerca lingua',
                      options: [
                        for (final language in translationLanguages)
                          ShioriChoice(language.$1, language.$2),
                      ],
                      onChanged: (code) async {
                        await translationPrefsStore.setTargetLanguage(code);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
                ShioriSettingsGroup(
                  title: 'Pacchetti scaricati',
                  children: [
                    if (_packs.isEmpty)
                      const ShioriSettingRow(
                        title: 'Nessun pacchetto',
                        subtitle: 'Compariranno dopo la prima traduzione.',
                      )
                    else
                      for (final pack in _packs)
                        ShioriSettingRow(
                          title: pack.name,
                          subtitle: formatPackSize(pack.bytes),
                          destructive: true,
                          onTap: () => _delete(pack),
                        ),
                  ],
                ),
              ],
            ),
    );
  }
}
