import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:simtack/core/offline/passport_record.dart';
import 'package:simtack/core/offline/qr_passport.dart';
import 'package:simtack/features/passport/ui/passport_unlock_screen.dart';

/// Regressions for the second QR / dashboard pass (Dec 2026).
void main() {
  const record = PassportRecord(
    patientCode: 'P-ROUND2AB',
    points: [
      PassportPoint(bodyRegion: 'Left Knee', severity: 4, painType: 'Dull'),
    ],
  );

  group('passportEnvelope tolerates copied links', () {
    final sealed = record.seal('ACDEFG');

    test('percent-encoded colon is decoded', () {
      final encoded = sealed.replaceFirst(':', '%3A');
      expect(passportEnvelope(encoded), sealed);
      expect(passportEnvelope('https://x.test/#/p/$encoded'), sealed);
    });

    test('surrounding whitespace is ignored', () {
      expect(passportEnvelope('  $sealed \n'), sealed);
    });

    test('malformed escapes do not throw', () {
      expect(passportEnvelope('https://x.test/#/p/%zz'), isNull);
    });

    test('a plain report link is not an envelope', () {
      expect(passportEnvelope('https://x.test/#/report/P-ABC12345'), isNull);
    });
  });

  group('unlock page', () {
    Future<void> pump(WidgetTester tester, String payload) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: PassportUnlockScreen(payload: payload),
      ));
    }

    testWidgets('a pasted report link says it needs internet', (tester) async {
      await pump(tester, 'https://x.test/#/report/P-ABC12345');
      await tester.enterText(find.byType(TextField), 'ACDEFG');
      await tester.tap(find.text('Show patient record'));
      await tester.pumpAndSettle();
      expect(find.textContaining('report link'), findsOneWidget);
    });

    testWidgets('three wrong phrases trigger a wait', (tester) async {
      await pump(tester, passportLink(record.seal('ACDEFG')));
      for (var i = 0; i < 3; i++) {
        await tester.enterText(find.byType(TextField), 'WWWWWW');
        await tester.tap(find.text('Show patient record'));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), 'ACDEFG');
      await tester.tap(find.text('Show patient record'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Too many wrong tries'), findsOneWidget);
      // The right phrase is held back during the wait, not accepted.
      expect(find.text('Patient record — opened offline'), findsNothing);
    });
  });
}
