import 'package:mangayomi/services/translation/mlkit_translation_engine.dart';
import 'package:mangayomi/services/translation/translation_pack_sizes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Asks before downloading missing language packs, showing size and progress.
Future<bool> ensureTranslationPacks(
  BuildContext context, {
  required String source,
  required String target,
}) async {
  final manager = translationPackManager();
  final missing = <String>[];
  for (final code in {if (source != 'und') source, target}) {
    if (!await manager.isReady(code)) missing.add(code);
  }
  if (missing.isEmpty) return true;
  if (!context.mounted) return false;
  final names = missing.map(translationLanguageName).join(', ');
  final size = formatPackSize(
    missing.fold<int>(0, (sum, code) => sum + translationPackBytes(code)),
  );
  final confirmed = await showShioriConfirm(
    context,
    title: 'Scarica i pacchetti lingua',
    message:
        'Per tradurre servono $names ($size). Il download avviene una sola volta; dopo funziona offline.',
    confirmLabel: 'Scarica',
  );
  if (!confirmed || !context.mounted) return false;

  final progress = ValueNotifier<(double, String)>((0, missing.first));
  final download = manager.ensurePacks(
    source: source,
    target: target,
    onProgress: (value, code) => progress.value = (value, code),
  );
  if (!context.mounted) return false;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return ValueListenableBuilder<(double, String)>(
        valueListenable: progress,
        builder: (context, state, _) {
          return ShioriDialog(
            title: 'Download in corso',
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${translationLanguageName(state.$2)} · $size',
                  style: context.shiori.caption,
                ),
                const SizedBox(height: ShioriSpace.s12),
                ShioriProgressBar(value: state.$1),
              ],
            ),
          );
        },
      );
    },
  );
  try {
    await download;
  } catch (_) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();
    return false;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  progress.dispose();
  return manager.isReady(target);
}
