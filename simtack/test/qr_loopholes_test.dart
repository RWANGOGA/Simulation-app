import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:simtack/core/network/api_client.dart';
import 'package:simtack/core/offline/passport_cipher.dart';
import 'package:simtack/core/offline/passport_codec.dart';
import 'package:simtack/core/offline/passport_phrase_input.dart';
import 'package:simtack/core/offline/passport_record.dart';
import 'package:simtack/core/offline/qr_passport.dart';
import 'package:simtack/features/passport/ui/passport_unlock_screen.dart';

/// Regressions for the QR passport review (Dec 2026). Each group names the
/// loophole it closes.
void main() {
  group('phrase box accepts what a real keyboard types', () {
    TextEditingValue type(String text) =>
        const PassportPhraseFormatter().formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );

    test('lower case becomes the printed upper case instead of vanishing', () {
      expect(type('acdefg').text, 'ACDEFG');
    });

    test('spaces and dashes from a read-aloud phrase are dropped', () {
      expect(type('acd-efg').text, 'ACDEFG');
      expect(type('ACD EFG').text, 'ACDEFG');
    });

    test('stops at the phrase length', () {
      expect(type('acdefghjk').text, hasLength(passportPhraseLength));
    });

    testWidgets('a lower-case phrase opens the passport on the web page',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      const record = PassportRecord(
        patientCode: 'P-LOWER1234',
        points: [
          PassportPoint(bodyRegion: 'Left Knee', severity: 5, painType: 'Dull'),
        ],
      );
      final link = passportLink(record.seal('ACDEFG'));

      await tester.pumpWidget(MaterialApp(
        home: PassportUnlockScreen(payload: link),
      ));
      // A hardware keyboard ignores TextCapitalization.characters.
      await tester.enterText(find.byType(TextField), 'acdefg');
      await tester.pump();
      expect(find.text('ACDEFG'), findsOneWidget);

      await tester.tap(find.text('Show patient record'));
      await tester.pumpAndSettle();

      expect(find.text('Patient record — opened offline'), findsOneWidget);
      expect(find.text('Patient P-LOWER1234'), findsOneWidget);
    });
  });

  group('the red-flag instruction on the card is shown', () {
    test('server action codes are spelled out, other text is kept', () {
      PassportRecord withAction(String? action) => PassportRecord(
            patientCode: 'P-X',
            points: const [],
            escalationAction: action,
          );
      expect(withAction('seek_emergency_care').escalationInstruction,
          'Seek emergency care now');
      expect(withAction('seek_urgent_care').escalationInstruction,
          'Seek urgent care today');
      expect(withAction('Go to the nearest unit.').escalationInstruction,
          'Go to the nearest unit.');
      expect(withAction(null).escalationInstruction, isNull);
      expect(withAction('  ').escalationInstruction, isNull);
    });

    testWidgets('the unlock page prints the action after opening',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      const record = PassportRecord(
        patientCode: 'P-FLAG1234',
        tier: 'red',
        escalationLevel: 'emergency',
        escalationAction: 'seek_emergency_care',
        points: [
          PassportPoint(
              bodyRegion: 'Chest / Heart', severity: 9, painType: 'Sharp'),
        ],
      );
      final link = passportLink(record.seal('ACDEFG'));

      await tester.pumpWidget(MaterialApp(
        home: PassportUnlockScreen(payload: link),
      ));
      await tester.enterText(find.byType(TextField), 'ACDEFG');
      await tester.tap(find.text('Show patient record'));
      await tester.pumpAndSettle();

      expect(find.text('Action: Seek emergency care now'), findsOneWidget);
    });
  });

  group('3D map visits still fit in the QR', () {
    test('the original dictionary indexes never move', () {
      // Printed cards carry these indexes. Inserting a name above any of them
      // would decode old cards into the wrong body region.
      const original = [
        'Abdomen (Lower Right)', 'Abdomen (Lower Left)', 'Abdomen (Upper)',
        'Chest / Heart', 'Headache / Cranial', 'Back Pain (Lower)',
        'Back Pain (Upper)', 'Right Arm / Shoulder', 'Left Arm / Shoulder',
        'Right Leg / Knee', 'Left Leg / Knee', 'Neck', 'Neck / Shoulders',
        'Back (Lumbar)', 'Left Arm', 'Right Arm', 'Left Leg', 'Right Leg',
        'Joint (Knee)', 'Flank / Kidney', 'Head',
      ];
      expect(passportRegionCodes.sublist(0, original.length), original);
    });

    test('every region the 3D atlas emits has a one-byte code', () {
      final source =
          File('web/anatomy3d/region-map.js').readAsStringSync();
      final names = RegExp(r"'((?:Left|Right) [A-Za-z /]+|Hips / Groin)'")
          .allMatches(source)
          .map((m) => m.group(1)!)
          .toSet();
      expect(names, isNotEmpty);
      final missing =
          names.where((n) => !passportRegionCodes.contains(n)).toList();
      expect(missing, isEmpty,
          reason: 'These 3D regions would be escaped as text and push limb '
              'visits past passportByteCeiling: $missing');
    });

    test('an eight-point limb visit still prints the encrypted passport', () {
      // Before the fix a visit like this (real 14-character patient code,
      // unrounded score) overran the ceiling and silently printed the
      // internet-only link instead.
      const regions = [
        'Left Knee', 'Right Shin / Calf', 'Left Shoulder', 'Right Wrist',
        'Hips / Groin', 'Neck', 'Chest / Heart', 'Left Foot',
      ];
      final results = [
        for (var i = 0; i < regions.length; i++)
          TriageResult(
            id: i,
            bodyRegion: regions[i],
            painType: 'Sharp',
            severity: 7,
            riskScore: 0.7166666666666667,
            visitId: '1733990000000-abc123',
            createdAt: DateTime.utc(2026, 12, 12, 10),
          ),
      ];
      final record = PassportRecord.fromResults(
        patientCode: 'P-ABCDEFGHJKLM',
        results: results,
      );
      expect(record.riskScore, 0.72);

      final payload = passportPayloadFor(
        record: record.toMap(),
        phrase: generatePassportPhrase(),
        patientCode: 'P-ABCDEFGHJKLM',
      );
      expect(passportCarriesRecord(payload), isTrue,
          reason: 'payload was ${payload.length} bytes');
    });
  });

  group('every scanner caller expects a QrScanResult', () {
    test('no caller types the scan result as a String', () {
      // QrScanScreen pops QrScanResult. The dashboard cast it `as String?` and
      // the sidebar pushed `<String>`, so both threw on every successful scan.
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final source = entity.readAsStringSync();
        if (!source.contains('QrScanScreen()')) continue;
        final bad = RegExp(
          r'push<String>\(\s*AppPageRoute\(builder: \(_\) => const QrScanScreen\(\)\)'
          r'|QrScanScreen\(\)\),?\s*\)\s*as String\?',
        );
        if (bad.hasMatch(source)) offenders.add(entity.path);
      }
      expect(offenders, isEmpty);
    });
  });
}
