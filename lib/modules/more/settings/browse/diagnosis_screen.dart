import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/diagnosis_header.dart';
import 'package:mangayomi/services/diagnosis_upload.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_probe.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shiori/shiori.dart';

/// Registro manuale, distinto dai controlli automatici.
class DiagnosisScreen extends StatefulWidget {
  const DiagnosisScreen({super.key});

  @override
  State<DiagnosisScreen> createState() => _DiagnosisScreenState();
}

class _DiagnosisScreenState extends State<DiagnosisScreen> {
  String? _selfTest;

  @override
  void initState() {
    super.initState();
    _fillHeader();
  }

  Future<void> _fillHeader() async {
    diagnosisLog.header = await diagnosisReportHeader();
    if (mounted) setState(() {});
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: diagnosisLog.exportReport()));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Diagnosi copiata')));
  }

  Future<void> _export() async {
    await SharePlus.instance.share(
      ShareParams(
        text: diagnosisLog.exportReport(),
        subject: 'Diagnosi Mangayomi',
      ),
    );
  }

  Future<void> _upload() async {
    try {
      final name = await uploadDiagnosisReport();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Diagnosi inviata: $name')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  void _runSelfTest() {
    try {
      final api = diagnosticApis();
      final result = const JsonEncoder.withIndent('  ').convert({
        for (final entry in api.entries)
          entry.key: entry.value ? 'Disponibile' : 'Mancante',
      });
      setState(() => _selfTest = result);
      recordDiagnosis(kind: 'self-test', message: result);
    } catch (_) {
      setState(
        () => _selfTest = 'Controllo del motore JavaScript non riuscito.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = diagnosisLog.exportReport();
    return Scaffold(
      appBar: AppBar(title: const Text('Diagnosi')),
      body: ListView(
        padding: const EdgeInsets.all(ShioriSpace.s16),
        children: [
          const DiagnosisTargetFields(),
          const SizedBox(height: ShioriSpace.s8),
          Wrap(
            spacing: ShioriSpace.s8,
            runSpacing: ShioriSpace.s8,
            children: [
              ShioriButton.secondary(onPressed: _copy, label: 'Copia diagnosi'),
              ShioriButton.secondary(
                onPressed: _export,
                label: 'Esporta report',
              ),
              ShioriButton.secondary(
                onPressed: _runSelfTest,
                label: 'Test API JS',
              ),
              ShioriButton.secondary(
                onPressed: _upload,
                label: 'Invia diagnosi',
              ),
            ],
          ),
          if (_selfTest != null) ...[
            const SizedBox(height: ShioriSpace.s16),
            SelectableText(_selfTest!),
          ],
          const SizedBox(height: ShioriSpace.s16),
          SelectableText(report),
        ],
      ),
    );
  }
}

/// I due campi vengono salvati insieme. Il token esistente non viene mai
/// letto nella schermata, nemmeno per mostrarlo oscurato.
class DiagnosisTargetFields extends StatefulWidget {
  const DiagnosisTargetFields({super.key}) : onSaved = null;
  const DiagnosisTargetFields.forApp({
    super.key,
    required Future<void> Function() this.onSaved,
  });
  bool get forPublicApp => onSaved != null;
  final Future<void> Function()? onSaved;
  @override
  State<DiagnosisTargetFields> createState() => _DiagnosisTargetFieldsState();
}

class _DiagnosisTargetFieldsState extends State<DiagnosisTargetFields> {
  final _repo = TextEditingController();
  final _token = TextEditingController();
  bool _busy = true;
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (widget.forPublicApp) {
      _busy = false;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final saved = await diagnosisRepoName();
      if (mounted) _repo.text = saved;
    } catch (_) {
      _notice = 'Sblocca il dispositivo per leggere il portachiavi.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _notice = null;
      _busy = true;
    });
    try {
      if (widget.forPublicApp) {
        await savePublicDiagnosisToken(_token.text);
      } else {
        await saveDiagnosisTarget(repo: _repo.text, token: _token.text);
      }
      if (!mounted) return;
      _token.clear();
      if (widget.onSaved != null) {
        await widget.onSaved!();
      } else {
        _notice = 'Destinazione salvata.';
      }
    } on DiagnosisUploadError catch (error) {
      _notice = error.message;
    } catch (_) {
      _notice = 'Impossibile salvare la destinazione nel portachiavi.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _repo.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.forPublicApp) ...[
        const Text('$publicDiagnosisRepo · ramo $publicDiagnosisBranch'),
        const SizedBox(height: ShioriSpace.s8),
        const Text(
          'Il file e la data sono pubblici. Il rapporto è cifrato per il PC di Adam. '
          'Usa un token GitHub limitato a questo repository con Contenuti: lettura e scrittura. Rimane nel portachiavi.',
        ),
      ] else ...[
        const Text(
          'Per il registro manuale usa un repository privato già esistente, separato dalla diagnosi automatica.',
        ),
        TextField(
          controller: _repo,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Repository privato',
            hintText: defaultManualDiagnosisRepo,
          ),
        ),
      ],
      TextField(
        controller: _token,
        enabled: !_busy,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: true,
        enableIMEPersonalizedLearning: false,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: 'Token GitHub',
          helperText: widget.forPublicApp
              ? 'Solo nell’app. Non inviarlo in chat.'
              : 'Lascia vuoto per mantenere quello salvato.',
          helperMaxLines: 2,
        ),
      ),
      if (_notice != null) Text(_notice!),
      const SizedBox(height: ShioriSpace.s8),
      ShioriButton(
        onPressed: _busy ? null : _save,
        label: widget.onSaved == null
            ? 'Salva destinazione'
            : 'Salva e invia il rapporto',
      ),
    ],
  );
}
