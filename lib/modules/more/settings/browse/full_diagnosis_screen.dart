import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/more/settings/browse/diagnosis_screen.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_checks.dart';
import 'package:mangayomi/services/diagnostics/full_diagnosis.dart';
import 'package:shiori/shiori.dart';

/// Si apre solo con il tasto esplicito nelle impostazioni. Nessuna prova
/// all'avvio dell'app, al ritorno in primo piano o durante la riproduzione.
class FullDiagnosisScreen extends StatefulWidget {
  const FullDiagnosisScreen({super.key, this.create});
  final FullDiagnosis Function()? create;

  @override
  State<FullDiagnosisScreen> createState() => _FullDiagnosisScreenState();
}

class _FullDiagnosisScreenState extends State<FullDiagnosisScreen>
    with WidgetsBindingObserver {
  late final FullDiagnosis _task;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _task = widget.create?.call() ?? FullDiagnosis();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_task.run());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _task.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _task.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final report = _task.packet;
    if (report == null) return;
    await Clipboard.setData(ClipboardData(text: report.content));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Rapporto tecnico copiato')));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _task.cancel();
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Diagnosi completa')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _task,
          builder: (context, _) {
            final done = _task.results.length;
            final total = _task.total;
            final delivery = _task.deliveryError;
            final results = _task.results;
            final ok = results
                .where((r) => r.principal.state == CheckState.ok)
                .length;
            final skipped = results.where((r) => r.principal.state.note).length;
            return ListView(
              padding: const EdgeInsets.all(ShioriSpace.s16),
              children: [
                if (_task.cancelled)
                  const Text('Diagnosi annullata. Nessun rapporto inviato.')
                else if (_task.localError != null)
                  Text(_task.localError!)
                else if (_task.running ||
                    _task.sending ||
                    _task.packet == null) ...[
                  Text(
                    _task.current,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: ShioriSpace.s8),
                  LinearProgressIndicator(
                    value: _task.sending ? null : done / total,
                  ),
                  const SizedBox(height: ShioriSpace.s8),
                  Text('$done di $total controlli completati'),
                  if (!_task.sending) ...[
                    const Text(
                      'Tieni l’app aperta. Sul ramo pubblico diagnosi apparirà un file cifrato, senza cronologia, credenziali o contenuti nel rapporto.',
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ShioriButton.quiet(
                        label: 'Annulla',
                        onPressed: _task.cancel,
                      ),
                    ),
                  ],
                ] else ...[
                  Text(
                    'Diagnosi completata',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '$ok riusciti · ${done - ok - skipped} da verificare · $skipped parziali o esclusi',
                  ),
                  const SizedBox(height: ShioriSpace.s8),
                  if (_task.sentTo != null) ...[
                    const Text('Rapporto cifrato inviato a GitHub.'),
                    SelectableText(_task.sentTo!),
                  ],
                  if (delivery != null) ...[
                    Text(delivery.message),
                    const SizedBox(height: ShioriSpace.s8),
                    if (delivery.configure)
                      DiagnosisTargetFields.forApp(onSaved: _task.send)
                    else
                      ShioriButton(
                        label: 'Riprova invio',
                        onPressed: _task.send,
                      ),
                  ],
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ShioriButton.secondary(
                      label: 'Copia rapporto',
                      onPressed: _copy,
                    ),
                  ),
                ],
                const SizedBox(height: ShioriSpace.s16),
                const Text(
                  'Controlli pubblici delle estensioni installate. Nessun accesso personale, ricerca o avvio di video.',
                ),
                if (_task.notProbed > 0)
                  Text(
                    'Fonti di altri archivi non controllate: ${_task.notProbed}.',
                  ),
                const SizedBox(height: ShioriSpace.s8),
                for (final result in results) _ResultTile(result: result),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({required this.result});
  final CheckResult result;

  @override
  Widget build(BuildContext context) {
    final main = result.principal;
    final state = main.state;
    final versions = [
      if (result.version != null) result.version!,
      if (result.hasUpdate) 'pubblicata ${result.listed}',
    ];
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      expandedAlignment: Alignment.centerLeft,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      leading: Icon(
        state == CheckState.ok
            ? Symbols.check_circle_rounded
            : state.note
            ? Symbols.info_rounded
            : Symbols.error_rounded,
        color: state == CheckState.ok || state.note
            ? null
            : Theme.of(context).colorScheme.error,
      ),
      title: Text(result.name),
      subtitle: Text(
        [
          if (versions.isNotEmpty) versions.join(' · '),
          if (result.id != null && state != CheckState.ok) main.step.label,
          state.label,
        ].join(' · '),
      ),
      children: [
        for (final part in result.parts) ...[
          Text(part.brief),
          for (final request in part.requests)
            Text(
              '${request.role.label} · ${request.host} · ${request.ms} ms · ${request.state.label}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (part.line != null) Text('Riga JavaScript: ${part.line}'),
          if (part.excluded > 0)
            Text('Richieste escluse dalla prova pubblica: ${part.excluded}'),
          const SizedBox(height: ShioriSpace.s8),
        ],
      ],
    );
  }
}
