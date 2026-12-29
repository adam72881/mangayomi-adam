import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/javascript/js_api_self_test.dart';
import 'package:mangayomi/eval/javascript/js_polyfills.dart';
import 'package:mangayomi/services/diagnosis_header.dart';
import 'package:mangayomi/services/diagnosis_upload.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shiori/shiori.dart';

/// Developer diagnosis: recent events, copy, export, and the JS API self-test.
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Diagnosi inviata: $name')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  void _runSelfTest() {
    final runtime = QuickJsRuntime2(stackSize: 4 * 1024 * 1024);
    try {
      runtime.enableHandlePromises();
      installJsPolyfills(runtime);
      final result = runtime.evaluate(jsApiSelfTestScript);
      final decoded = jsonDecode(result.stringResult);
      setState(
        () => _selfTest = const JsonEncoder.withIndent('  ').convert(decoded),
      );
      recordDiagnosis(kind: 'self-test', message: result.stringResult);
    } catch (error) {
      setState(() => _selfTest = error.toString());
      recordDiagnosis(kind: 'self-test', message: error.toString());
    } finally {
      runtime.dispose();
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
          TextField(
            decoration: const InputDecoration(
              labelText: 'Repository diagnosi',
              hintText: defaultDiagnosisRepo,
            ),
            onSubmitted: (value) => saveDiagnosisTarget(repo: value, token: ''),
          ),
          TextField(
            decoration: const InputDecoration(labelText: 'Token GitHub'),
            obscureText: true,
            onSubmitted: (value) => saveDiagnosisTarget(
              repo: defaultDiagnosisRepo,
              token: value,
            ),
          ),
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
