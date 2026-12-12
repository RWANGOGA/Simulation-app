import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simtack/core/network/api_client.dart';
import 'package:simtack/core/offline/passport_record.dart';
import 'package:simtack/core/offline/qr_passport.dart';
import 'package:simtack/features/passport/ui/passport_unlock_screen.dart';

void main() {
  testWidgets('a generic scanner link unlocks locally with the printed phrase',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const phrase = 'ACDEFG';
    const record = PassportRecord(
      patientCode: 'P-OPEN1234',
      tier: 'orange',
      points: [
        PassportPoint(
          bodyRegion: 'Chest / Heart',
          severity: 8,
          painType: 'crushing',
        ),
      ],
    );
    final link = passportLink(record.seal(phrase));

    await tester.pumpWidget(MaterialApp(
      home: PassportUnlockScreen(payload: link),
    ));

    expect(find.text('Unlock this passport'), findsOneWidget);

    await tester.enterText(find.byType(TextField), phrase);
    await tester.tap(find.text('Show patient record'));
    await tester.pumpAndSettle();

    expect(find.text('Patient record — opened offline'), findsOneWidget);
    expect(find.text('Patient P-OPEN1234'), findsOneWidget);
    expect(find.textContaining('Chest / Heart'), findsOneWidget);
  });

  testWidgets('a misread QR can be recovered by pasting the full code',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const phrase = 'ACDEFG';
    const record = PassportRecord(
      patientCode: 'P-OPEN1234',
      points: [PassportPoint(bodyRegion: 'Head', severity: 2, painType: 'dull')],
    );
    final goodLink = passportLink(record.seal(phrase));
    // Invalid base64 characters stand in for the corruption a camera makes
    // when it loses part of a symbol; the page must call it unreadable, not
    // blame the phrase.
    final brokenLink = '${goodLink.substring(0, goodLink.length - 3)}!!!';

    await tester.pumpWidget(MaterialApp(
      home: PassportUnlockScreen(payload: brokenLink),
    ));
    await tester.enterText(find.byType(TextField), phrase);
    await tester.tap(find.text('Show patient record'));
    await tester.pumpAndSettle();

    expect(find.textContaining('could not read this code'), findsOneWidget);

    await tester.tap(find.text('Paste the full scanned code instead'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, goodLink);
    await tester.tap(find.text('Use this code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, phrase);
    await tester.tap(find.text('Show patient record'));
    await tester.pumpAndSettle();

    expect(find.text('Patient record — opened offline'), findsOneWidget);
    expect(find.text('Patient P-OPEN1234'), findsOneWidget);
  });

  testWidgets('opened passport shows captured demographics and symptom details',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const phrase = 'ACDEFG';
    final record = PassportRecord.fromResults(
      patientCode: 'P-COMPLETE',
      results: [
        TriageResult(
          id: 1,
          bodyRegion: 'Chest / Heart',
          severity: 7,
          painType: 'Crushing',
          direction: 'Towards Back',
          depth: 'Deep',
          expansionBehavior: 'Spreading',
          symptomDescription: 'Pain worsens after walking',
          triggers: const ['Walking'],
          relievers: const ['Rest'],
          dailyLimitations: const ['Climbing stairs'],
          questionAnswers: const {'When did it start?': 'This morning'},
          patientAge: 41,
          patientGender: 'Female',
          patientWeight: 82,
          patientHeight: 160,
          patientName: 'Amina Nakato',
          patientPhone: '+256700000000',
          patientNextOfKinName: 'Joan Nakato',
          createdAt: DateTime.utc(2026, 12, 12),
        ),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: PassportUnlockScreen(payload: passportLink(record.seal(phrase))),
    ));
    await tester.enterText(find.byType(TextField), phrase);
    await tester.tap(find.text('Show patient record'));
    await tester.pumpAndSettle();

    for (final content in const [
      'Name: Amina Nakato',
      'Age: 41',
      'Gender: Female',
      'Weight: 82.0 kg',
      'Height: 160.0 cm',
      'Phone: +256700000000',
      'Next of kin: Joan Nakato',
      'Direction: Towards Back',
      'Depth: Deep',
      'Spread: Spreading',
      'Description: Pain worsens after walking',
      'Worsened by: Walking',
      'Relieved by: Rest',
      'Daily limitations: Climbing stairs',
      'When did it start?: This morning',
    ]) {
      expect(find.text(content), findsOneWidget, reason: content);
    }
  });

  testWidgets('a wrong phrase stays on the entry step with a reason',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const record = PassportRecord(
      patientCode: 'P-OPEN1234',
      points: [PassportPoint(bodyRegion: 'Head', severity: 1, painType: 'dull')],
    );
    final link = passportLink(record.seal('ABCDEF'));

    await tester.pumpWidget(MaterialApp(
      home: PassportUnlockScreen(payload: link),
    ));
    await tester.enterText(find.byType(TextField), 'ZZZZZZ');
    await tester.tap(find.text('Show patient record'));
    await tester.pumpAndSettle();

    expect(find.text('Unlock this passport'), findsOneWidget);
    expect(find.textContaining('do not match this card'), findsOneWidget);
    expect(find.text('Patient record — opened offline'), findsNothing);
  });
}
