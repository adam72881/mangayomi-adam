import 'package:mangayomi/services/source_login_store.dart';

/// OTP and 2FA values are single-use. They must not be written to storage.
bool isOtpLoginField(SourceLoginField field) {
  final type = field.type.trim().toLowerCase();
  if (type == 'otp' || type == '2fa' || type == 'totp') return true;
  final key = field.key.trim().toLowerCase();
  return key == 'otp' || key == '2fa' || key == 'totp';
}

Map<String, String> credentialsWithoutOtp(
  Map<String, String> fields,
  List<SourceLoginField> declared,
) {
  final otpKeys = {
    for (final field in declared)
      if (isOtpLoginField(field)) field.key,
  };
  return {
    for (final entry in fields.entries)
      if (!otpKeys.contains(entry.key) &&
          entry.key.toLowerCase() != 'otp' &&
          entry.key.toLowerCase() != '2fa')
        entry.key: entry.value,
  };
}

bool loginNeedsFreshOtp(List<SourceLoginField> fields) {
  return fields.any(isOtpLoginField);
}
