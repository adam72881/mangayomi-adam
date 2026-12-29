import 'dart:async';
import 'dart:convert';

import 'package:mangayomi/services/diagnostics/diagnosis_redact.dart';

/// One recorded diagnostic event.
class DiagnosisEvent {
  DiagnosisEvent({
    required this.kind,
    required this.message,
    this.sourceName,
    this.functionName,
    this.line,
    DateTime? at,
  }) : at = at ?? DateTime.now();

  final DateTime at;
  final String kind;
  final String message;
  final String? sourceName;
  final String? functionName;
  final int? line;

  String format() {
    final where = [
      if (sourceName != null && sourceName!.isNotEmpty) sourceName,
      if (functionName != null && functionName!.isNotEmpty) functionName,
      if (line != null) 'line $line',
    ].join(' · ');
    final prefix = where.isEmpty ? kind : '$kind · $where';
    return '${at.toIso8601String()} $prefix\n$message';
  }
}

/// Ring of recent extension, HTTP, WebView, player, image, and preference events.
class DiagnosisLog {
  DiagnosisLog({this.limit = 200});

  final int limit;
  final List<DiagnosisEvent> _events = [];

  List<DiagnosisEvent> get events => List.unmodifiable(_events);

  void add(DiagnosisEvent event) {
    _events.add(event);
    if (_events.length > limit) {
      _events.removeRange(0, _events.length - limit);
    }
  }

  void clear() => _events.clear();

  /// Header lines filled by the diagnosis screen before export.
  String header = '';

  /// Full report with secrets removed.
  String exportReport() {
    final body = _events.map((event) => event.format()).join('\n\n');
    final text = body.isEmpty ? 'No diagnosis events.' : body;
    final report = header.trim().isEmpty ? text : '${header.trim()}\n\n$text';
    return redactDiagnosis(report);
  }
}

final diagnosisLog = DiagnosisLog();

/// Records an event. Safe to call from any isolate that shares this library
/// instance; the UI isolate owns the log the report reads.
void recordDiagnosis({
  required String kind,
  required String message,
  String? sourceName,
  String? functionName,
  int? line,
}) {
  // Logging must not sit on the request or folder-open path.
  scheduleMicrotask(() {
    final event = DiagnosisEvent(
      kind: kind,
      message: message,
      sourceName: sourceName,
      functionName: functionName,
      line: line,
    );
    diagnosisLog.add(event);
    // JavaScript sources run in an isolate. The UI log lives on the main
    // isolate, so the worker prints the event and the pool records it there.
    // ignore: avoid_print
    print(
      'DIAGNOSIS ${jsonEncode({'kind': kind, 'message': message, 'sourceName': sourceName, 'functionName': functionName, 'line': line})}',
    );
  });
}

/// Records an event that arrived from an extension isolate.
bool recordDiagnosisLine(String line) {
  const prefix = 'DIAGNOSIS ';
  if (!line.startsWith(prefix)) return false;
  try {
    final data =
        jsonDecode(line.substring(prefix.length)) as Map<String, dynamic>;
    diagnosisLog.add(
      DiagnosisEvent(
        kind: data['kind']?.toString() ?? 'event',
        message: data['message']?.toString() ?? '',
        sourceName: data['sourceName']?.toString(),
        functionName: data['functionName']?.toString(),
        line: data['line'] is int
            ? data['line'] as int
            : int.tryParse('${data['line']}'),
      ),
    );
  } catch (_) {}
  return true;
}

/// Pulls a function name and line out of a QuickJS error when they are present.
({String? functionName, int? line}) parseJsErrorLocation(String reported) {
  final match = RegExp(
    r'at\s+([A-Za-z0-9_$.]+)\s+\(([^)]*?):(\d+)(?::\d+)?\)',
  ).firstMatch(reported);
  if (match == null) return (functionName: null, line: null);
  return (functionName: match[1], line: int.tryParse(match[3] ?? ''));
}
