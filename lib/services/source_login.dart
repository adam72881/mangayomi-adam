import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/services/login_otp.dart';
import 'package:mangayomi/services/source_login_store.dart';

Future<bool> sourceSupportsLogin(Source source) async {
  try {
    return await getIsolateService.get<bool>(
      source: source,
      serviceType: 'supportsLogin',
    );
  } catch (_) {
    return false;
  }
}

Future<List<SourceLoginField>> sourceLoginFields(Source source) async {
  final raw = await getIsolateService.get<List<dynamic>>(
    source: source,
    serviceType: 'loginFields',
  );
  return [
    for (final field in raw)
      if (field is Map)
        SourceLoginField.fromJson(field.cast<String, dynamic>()),
  ].where((field) => field.key.isNotEmpty).toList();
}

Future<void> loginSource(Source source, Map<String, String> fields) async {
  final id = source.id;
  if (id == null) throw StateError('Source is not installed');
  final result = await getIsolateService.get<dynamic>(
    source: source,
    serviceType: 'login',
    fields: fields,
  );
  final declared = await sourceLoginFields(source);
  await sourceLoginStore.saveCredentials(
    id,
    credentialsWithoutOtp(fields, declared),
  );
  final session = SourceLoginSession.fromLoginResult(result);
  await sourceLoginStore.saveSession(
    id,
    SourceLoginSession(
      cookies: session.cookies,
      headers: session.headers,
      allowedLoginDomains: session.allowedLoginDomains,
      sourceBaseUrl: source.baseUrl,
    ),
  );
}

Future<void> logoutSource(Source source) async {
  final id = source.id;
  try {
    await getIsolateService.get<bool>(source: source, serviceType: 'logout');
  } catch (_) {}
  if (id != null) await sourceLoginStore.clear(id);
}

/// Re-runs login with the stored fields. Returns false when nothing is stored.
Future<bool> reloginSource(Source source) async {
  final id = source.id;
  if (id == null) return false;
  final fields = await sourceLoginStore.readCredentials(id);
  if (fields == null || fields.isEmpty) return false;
  final declared = await sourceLoginFields(source);
  if (loginNeedsFreshOtp(declared)) return false;
  await loginSource(source, fields);
  return true;
}

Future<T> retryAfterLogin<T>(Source source, Future<T> Function() action) async {
  try {
    return await action();
  } catch (error) {
    if (!isNotLoggedInError(error)) rethrow;
    final renewed = await reloginSource(source);
    if (!renewed) {
      throw Exception(
        '${source.name ?? 'This source'} login expired. Log in again.',
      );
    }
    return await action();
  }
}
