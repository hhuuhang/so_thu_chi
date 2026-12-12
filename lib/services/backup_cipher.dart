import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// STC2 | 16-byte salt | 12-byte nonce | encrypted gzip(JSON) | 16-byte tag.
/// The format version fixes the KDF and its work factor.
abstract final class BackupCipher {
  static const _header = [0x53, 0x54, 0x43, 0x32];
  static const maxBytes = 64 * 1024 * 1024;
  static const minPasswordLength = 10;

  static bool isEncrypted(List<int> bytes) =>
      bytes.length >= 4 &&
      bytes[0] == _header[0] &&
      bytes[1] == _header[1] &&
      bytes[2] == _header[2] &&
      bytes[3] == _header[3];

  static Future<SecretKey> _key(String password, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 600000, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  static Future<Uint8List> seal(String json, String password) =>
      Isolate.run(() async {
        if (password.trim().length < minPasswordLength) {
          throw const FormatException('passwordShort');
        }
        final plain = utf8.encode(json);
        if (plain.length > maxBytes) {
          throw const FormatException('backupTooLarge');
        }
        final random = Random.secure();
        final salt = List.generate(16, (_) => random.nextInt(256));
        final box = await AesGcm.with256bits().encrypt(
          gzip.encode(plain),
          secretKey: await _key(password, salt),
          aad: _header,
        );
        final data = (BytesBuilder(copy: false)
              ..add(_header)
              ..add(salt)
              ..add(box.concatenation()))
            .takeBytes();
        if (data.length > maxBytes) {
          throw const FormatException('backupTooLarge');
        }
        return data;
      });

  static Future<String> open(Uint8List data, String password) =>
      Isolate.run(() async {
        if (!isEncrypted(data) || data.length <= 48 || data.length > maxBytes) {
          throw const FormatException('backupInvalid');
        }
        final box = SecretBox.fromConcatenation(Uint8List.sublistView(data, 20),
            nonceLength: 12, macLength: 16);
        final List<int> compressed;
        try {
          compressed = await AesGcm.with256bits().decrypt(box,
              secretKey: await _key(password, data.sublist(4, 20)),
              aad: _header);
        } on SecretBoxAuthenticationError {
          throw const FormatException('backupLocked');
        }
        final output = BytesBuilder(copy: false);
        await for (final chunk in gzip.decoder.bind(Stream.value(compressed))) {
          if (output.length + chunk.length > maxBytes) {
            throw const FormatException('backupTooLarge');
          }
          output.add(chunk);
        }
        return utf8.decode(output.takeBytes());
      });
}
