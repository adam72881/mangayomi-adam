import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';
import 'package:mangayomi/services/secure_storage.dart';

const diagnosisRepoKey = 'diagnosis_github_repo';
const diagnosisTokenKey = 'diagnosis_github_token';
const defaultDiagnosisRepo = 'adam72881/mangayomi-diagnostics';

Future<String> diagnosisRepoName() async {
  final stored = await secureStorage.read(key: diagnosisRepoKey);
  if (stored == null || stored.trim().isEmpty) return defaultDiagnosisRepo;
  return stored.trim();
}

Future<void> saveDiagnosisTarget({
  required String repo,
  required String token,
}) async {
  await secureStorage.write(key: diagnosisRepoKey, value: repo.trim());
  if (token.trim().isNotEmpty) {
    await secureStorage.write(key: diagnosisTokenKey, value: token.trim());
  }
}

/// Uploads the redacted report as a file. The token stays in secure storage.
Future<String> uploadDiagnosisReport() async {
  final token = await secureStorage.read(key: diagnosisTokenKey);
  if (token == null || token.isEmpty) {
    throw StateError('Manca il token GitHub per la diagnosi.');
  }
  final repo = await diagnosisRepoName();
  final report = redactDiagnosis(diagnosisLog.exportReport());
  final name =
      'diagnosi-${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}.txt';
  final response = await http.put(
    Uri.parse('https://api.github.com/repos/$repo/contents/$name'),
    headers: {
      'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
      'Content-Type': 'application/json',
    },
    body: jsonEncode({
      'message': 'Diagnosi Mangayomi',
      'content': base64Encode(utf8.encode(report)),
    }),
  );
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw StateError('Invio non riuscito (${response.statusCode}).');
  }
  return name;
}
