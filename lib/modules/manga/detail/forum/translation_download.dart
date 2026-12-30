import 'dart:async';

import 'package:mangayomi/services/translation/mlkit_translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_manager.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<bool> ensureTranslationPacks(
  BuildContext context, {
  required String source,
  required String target,
  TranslationPackManager? manager,
}) async {
  final packs = manager ?? translationPackManager();
  final from = source.isEmpty || source == 'und' ? 'en' : source;
  if (from == target) return true;
  final missing = await packs.missingPacks([from, target]);
  if (missing.isEmpty) return true;
  if (!context.mounted) return false;
  final newPacks = missing.where((code) => !packs.isDownloading(code)).toList();
  if (newPacks.isNotEmpty) {
    final names = newPacks.map(translationLanguageName).join(', ');
    final size = formatPackSize(
      newPacks.fold<int>(0, (sum, code) => sum + translationPackBytes(code)),
    );
    final confirmed = await showShioriConfirm(
      context,
      title: 'Scarica i pacchetti lingua',
      message:
          'Per tradurre servono $names (circa $size). Dopo il download potrai tradurre offline.',
      confirmLabel: 'Scarica',
    );
    if (!confirmed || !context.mounted) return false;
  }
  return downloadTranslationPacks(context, missing, manager: packs);
}

Future<bool> downloadTranslationPacks(
  BuildContext context,
  List<String> codes, {
  required TranslationPackManager manager,
}) async {
  if (codes.isEmpty) return true;
  final messenger = ScaffoldMessenger.of(context);
  final done = await showDialog<bool>(
    context: context,
    builder: (dialog) => _PackDialog(
      manager: manager,
      codes: codes,
      messenger: messenger,
      retry: () {
        if (context.mounted) {
          unawaited(downloadTranslationPacks(context, codes, manager: manager));
        }
      },
    ),
  );
  return done ?? false;
}

class _PackDialog extends StatefulWidget {
  const _PackDialog({
    required this.manager,
    required this.codes,
    required this.messenger,
    required this.retry,
  });
  final TranslationPackManager manager;
  final List<String> codes;
  final ScaffoldMessengerState messenger;
  final VoidCallback retry;

  @override
  State<_PackDialog> createState() => _PackDialogState();
}

class _PackDialogState extends State<_PackDialog> {
  Timer? _clock;
  int _seconds = 0;
  int _complete = 0;
  late String _current = widget.codes.first;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final messenger = widget.messenger;
    final retry = widget.retry;
    final manager = widget.manager;
    final codes = widget.codes;
    final route = ModalRoute.of(context);
    final start = Stopwatch()..start();
    setState(() {
      _failed = false;
      _seconds = 0;
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds = start.elapsed.inSeconds);
    });
    try {
      await manager.installPacks(
        codes,
        onProgress: (done, code) {
          if (!mounted) return;
          setState(() {
            _current = code;
            _complete = done;
          });
        },
      );
    } catch (_) {
      if (mounted && route?.isCurrent == true) {
        setState(() => _failed = true);
      } else if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: const Text('Download della lingua non riuscito.'),
            action: SnackBarAction(label: 'Riprova', onPressed: retry),
          ),
        );
      }
      return;
    } finally {
      _clock?.cancel();
    }
    // Chiudere solo questa finestra. L'utente può essere già tornato a leggere.
    if (mounted && route?.isCurrent == true) Navigator.pop(context, true);
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Download completato: ${codes.map(translationLanguageName).join(', ')}.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final elapsed =
        '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';
    final language = translationLanguageName(_current);
    return ShioriDialog(
      title: _failed ? 'Download non riuscito' : 'Download in corso',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_failed)
            Text(
              'Non ho potuto installare il pacchetto $language. Controlla la connessione e lo spazio disponibile.',
            )
          else ...[
            Text(
              '$language · circa ${formatPackSize(translationPackBytes(_current))}',
            ),
            const SizedBox(height: ShioriSpace.s12),
            const LinearProgressIndicator(semanticsLabel: 'Download in corso'),
            const SizedBox(height: ShioriSpace.s8),
            Text(
              'Pacchetti completati: $_complete di ${widget.codes.length} · $elapsed',
            ),
            const SizedBox(height: ShioriSpace.s8),
            Text(
              'Puoi chiudere la finestra. Lascia aperta l’app per completare il download.',
              style: context.shiori.caption,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Chiudi'),
        ),
        if (_failed)
          FilledButton(onPressed: _start, child: const Text('Riprova')),
      ],
    );
  }
}
