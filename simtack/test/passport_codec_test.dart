import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:simtack/core/offline/passport_codec.dart';

/// The bytes behind a printed passport.
///
/// These tests protect two separate promises: a record that is sealed must come
/// back exactly as it went in, and the printed form must stay small enough that
/// an ordinary camera sees a link rather than a wall of base64.
void main() {
  Map<String, dynamic> record() => {
        'c': 'A1B2C3D4E5F6G7H8',
        'i': 'v-0123456789abcdef',
        't': '2026-10-27T09:41:00.000Z',
        'k': 0.73,
        'g': 'orange',
        'e': 'urgent',
        'a': 'Go to the nearest emergency unit today.',
        'p': [
          {'r': 'Chest / Heart', 's': 9, 'y': 'Burning', 'g': 'red'},
          {'r': 'Neck / Shoulders', 's': 4, 'y': 'dull'},
        ],
      };

  group('compact passport record', () {
    test('round-trips every field exactly', () {
      final original = record();
      final decoded = decodePassportRecord(encodePassportRecord(original));

      expect(decoded, original);
    });

    test('keeps a region or pain type it has no code for', () {
      final original = {
        'c': 'P-UNKNOWN',
        'p': [
          {
            'r': 'A region from a future intake form',
            's': 6,
            'y': 'electric',
          },
        ],
      };

      expect(
        decodePassportRecord(encodePassportRecord(original)),
        original,
      );
    });

    test('keeps the spelling of a lower-case pain type', () {
      final original = {
        'c': 'P-CASE',
        'p': [
          {'r': 'Left Arm', 's': 3, 'y': 'burning'},
        ],
      };

      expect(
        decodePassportRecord(encodePassportRecord(original)),
        original,
      );
    });

    test('round-trips demographics and complete point details', () {
      final original = {
        'c': 'P-COMPLETE',
        'd': {
          'a': 41,
          'g': 'Female',
          'w': 82.0,
          'h': 160.0,
          'n': 'Amina Nakato',
          'b': '1985-04-03',
          'p': '+256700000000',
          'x': 'Kampala',
          'k': 'Joan Nakato',
          'j': '+256700000001',
          'o': 'Kampala Hospital',
        },
        'p': [
          {
            'r': 'Chest / Heart',
            's': 7,
            'y': 'Crushing',
            'd': 'Towards Back',
            'h': 'Deep',
            'b': 'Spreading',
            'n': 'Pain worsens after walking',
            'w': ['Walking'],
            'l': ['Rest'],
            'f': ['Climbing stairs'],
            'q': {'When did it start?': 'This morning'},
          },
        ],
      };

      expect(
        decodePassportRecord(encodePassportRecord(original)),
        original,
      );
    });

    test('is far smaller than the JSON it replaced', () {
      // This is the whole reason the format exists. The old JSON record was
      // readable but its field names and punctuation dominated the payload.
      final original = record();
      final jsonBytes = utf8.encode(jsonEncode(original)).length;
      final compactBytes = encodePassportRecord(original).length;

      expect(
        compactBytes,
        lessThan(jsonBytes ~/ 2),
        reason: 'compact=$compactBytes JSON=$jsonBytes — the printed link is '
            'still dominated by the record',
      );
    });

    test('keeps a long escalation action', () {
      // Server referral text can exceed one byte's length range. It must come
      // back whole rather than truncate an instruction a clinician acts on.
      final long = 'Go to the nearest emergency unit. ' * 20;
      final original = {
        'c': 'P-LONG',
        'a': long,
        'p': const [],
      };

      expect(
        decodePassportRecord(encodePassportRecord(original)),
        original,
      );
    });

    test('reads the JSON plaintext printed by earlier builds', () {
      // Cards already on paper cannot be reissued, so the decoder has to keep
      // understanding the format those cards were sealed with.
      final original = record();
      final legacyJson = Uint8List.fromList(utf8.encode(jsonEncode(original)));

      expect(decodePassportRecord(legacyJson), original);
    });

    test('reads compact version-two records already printed on cards', () {
      final oldCompact = Uint8List.fromList([
        2, // version
        0, // flags
        3, 0x4F, 0x4C, 0x44, // patient code "OLD"
        0, // no points
      ]);

      expect(
        decodePassportRecord(oldCompact),
        {'c': 'OLD', 'p': <Map<String, dynamic>>[]},
      );
    });

    test('writes the timestamp as two big-endian 32-bit words', () {
      // The web build cannot call ByteData.setUint64/getUint64 — doing so
      // throws at runtime and used to blank the QR page. The bytes must stay
      // exactly the same so cards printed by mobile builds still decode.
      const iso = '2026-10-27T09:41:00.000Z';
      final bytes = encodePassportRecord({'c': 'AB', 't': iso});
      final millis = DateTime.parse(iso).millisecondsSinceEpoch;

      // version, flags (hasCreated), code length, 'A', 'B' — then the 8-byte
      // timestamp, then the (empty) point count.
      expect(bytes.sublist(0, 5), [passportRecordVersion, 0x02, 2, 0x41, 0x42]);
      expect(bytes, hasLength(14));

      final expected = ByteData(8)
        ..setUint32(0, millis ~/ 0x100000000)
        ..setUint32(4, millis % 0x100000000);
      expect(bytes.sublist(5, 13), expected.buffer.asUint8List());
      expect(decodePassportRecord(bytes)['t'], iso);
    });

    test('never uses 64-bit typed-data accessors dart2js cannot run', () {
      // Guards the exact regression that blanked the web QR page. Comments are
      // stripped so the explanatory note above this test does not trip it.
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        for (final line in entity.readAsLinesSync()) {
          final code = line.split('//').first;
          if (code.contains('setUint64(') ||
              code.contains('getUint64(') ||
              code.contains('Uint64List')) {
            offenders.add('${entity.path}: ${line.trim()}');
          }
        }
      }

      expect(
        offenders,
        isEmpty,
        reason: 'dart2js throws "Uint64 accessor not supported" for these; '
            'encode/decode 64-bit values as two 32-bit words instead. '
            'Offenders: $offenders',
      );
    });

    test('refuses a version it does not know', () {
      expect(
        () => decodePassportRecord(Uint8List.fromList([99, 0])),
        throwsFormatException,
      );
    });

    test('refuses a truncated record instead of inventing fields', () {
      final bytes = encodePassportRecord(record());

      expect(
        () => decodePassportRecord(bytes.sublist(0, bytes.length - 2)),
        throwsFormatException,
      );
    });
  });
}
