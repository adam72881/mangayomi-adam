import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shiori/shiori.dart';

/// Recent requests and JavaScript errors for one extension.
class ExtensionLogScreen extends StatelessWidget {
  const ExtensionLogScreen({super.key, required this.sourceName});

  final String sourceName;

  String _report() {
    final events = diagnosisLog.events
        .where(
          (event) =>
              event.sourceName == null ||
              event.sourceName == sourceName ||
              event.kind == 'http' ||
              event.kind == 'js-error',
        )
        .where(
          (event) =>
              event.sourceName == sourceName ||
              (event.sourceName == null && event.message.contains(sourceName)),
        )
        .toList();
    final body = events.isEmpty
        ? 'Nessun evento per questa estensione.'
        : events.map((event) => event.format()).join('\n\n');
    return redactDiagnosis(body);
  }

  @override
  Widget build(BuildContext context) {
    final report = _report();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro estensione'),
        actions: [
          IconButton(
            tooltip: 'Copia',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Registro copiato')),
                );
              }
            },
            icon: const Icon(Icons.copy),
          ),
          IconButton(
            tooltip: 'Condividi',
            onPressed: () {
              SharePlus.instance.share(
                ShareParams(text: report, subject: 'Registro $sourceName'),
              );
            },
            icon: const Icon(Icons.share),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(ShioriSpace.s16),
        child: SelectableText(report),
      ),
    );
  }
}
