import 'dart:convert';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;

// Solo la chiave pubblica del destinatario, mai il token o la chiave di
// lettura. Non accettare una chiave fornita dal repository o da una fonte.
const diagnosisKeyId =
    '6c8b384bae17f1c6ce453d52ba9553931ff76ab27825eab7d00f32eaed059052';
const _recipient = '''-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAu2QpvCWVbVJg+8hOMaOg
y8VhCtbZMmeNVNnkx9bfT1ebdidc3aQz/9nx8xyWpDJgpd2jXXMfTOiMRqqGflC2
WwIsjfrvRWkN5TjD4Bl7699ALC/uV1zAzIoWdBKup8m4XGGfc2iagw8xfXOwUFUO
PplOIB85G2zede0Lgm5LawYaDENS7JCzRb48PA83trAVtcwTVw9wLksJosG5ZE3Z
W8gDV7S3b2P/8u/D1NnBkmKrKw9xgnjKp7smTlF8cUSXGOfoTONQf3WmzzSqIElq
FBm47zZkglHO8lgzeHbRI3ncr9vOMc51a563jAeEmAGWdjs7aT2RZ3AypQMkKTDy
XOHOK7MSWwe9tqJl8T3cW8z2bkRNFasGjz3o+EjSwt+1kx1KwA6qyrJo/cex4E0T
0tPZyroRmtbVnRn/CQ9ak2cifsXCl5irvs4ROBnbF3lxS93UObSMLPPDYpZdOxdz
fhphvsM1u5FE/soPAvxOS/XF+hurk7IsamoDqRnCcfqzAgMBAAE=
-----END PUBLIC KEY-----''';

String _url64(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

/// JWE compatto (RFC 7516 e 7518). L'intestazione autenticata non contiene
/// dati sul dispositivo. Ogni nuovo rapporto ha chiave e nonce indipendenti.
String sealDiagnosis(String report) {
  final header = _url64(
    utf8.encode(
      jsonEncode({
        'alg': 'RSA-OAEP-256',
        'enc': 'A256GCM',
        'kid': diagnosisKeyId,
        'cty': 'application/json',
      }),
    ),
  );
  final publicKey = enc.RSAKeyParser().parse(_recipient);
  final wrap = enc.RSA(
    publicKey: publicKey as dynamic,
    encoding: enc.RSAEncoding.OAEP,
    digest: enc.RSADigest.SHA256,
  );
  final key = enc.Key.fromSecureRandom(32);
  final iv = enc.IV.fromSecureRandom(12);
  try {
    final encryptedKey = wrap.encrypt(key.bytes);
    final aes = enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm));
    final sealed = aes
        .encrypt(
          report,
          iv: iv,
          associatedData: Uint8List.fromList(ascii.encode(header)),
        )
        .bytes;
    final tagStart = sealed.length - 16;
    return [
      header,
      _url64(encryptedKey.bytes),
      _url64(iv.bytes),
      _url64(sealed.sublist(0, tagStart)),
      _url64(sealed.sublist(tagStart)),
    ].join('.');
  } finally {
    key.bytes.fillRange(0, key.bytes.length, 0);
  }
}
