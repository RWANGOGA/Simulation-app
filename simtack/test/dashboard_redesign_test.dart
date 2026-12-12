import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:simtack/core/theme/github_kit.dart';
import 'package:simtack/core/theme/github_palette.dart';
import 'package:simtack/features/dashboard/ui/session_format.dart';
import 'package:simtack/features/dashboard/ui/session_table.dart';
import 'package:simtack/l10n/app_localizations.dart';

Widget _wrap(Widget child, {double width = 1200}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: width, child: child),
        ),
      ),
    );

void main() {
  group('one risk mapping for every console screen', () {
    test('a whole-number score is accepted, not a crash', () {
      // JSON gives `1` and `0` as int on mobile; the old `double?` parameter
      // threw a TypeError for them.
      expect(riskBandFor(1), RiskBand.high);
      expect(riskBandFor(0), RiskBand.low);
      expect(riskBandFor(0.55), RiskBand.medium);
      expect(riskBandFor(null), RiskBand.unknown);
      expect(riskBandFor('0.9'), RiskBand.unknown);
    });

    test('filter keys are what the repository filters on', () {
      // The dashboard used to send High/Med/Low, which matched nothing.
      expect(RiskBand.high.filterKey, 'HIGH');
      expect(RiskBand.medium.filterKey, 'MEDIUM');
      expect(RiskBand.low.filterKey, 'LOW');
      for (final band in [RiskBand.high, RiskBand.medium, RiskBand.low]) {
        expect(RiskBand.fromFilterKey(band.filterKey), band);
      }
      expect(RiskBand.fromFilterKey('Med'), isNull);
    });

    test('a bad timestamp is a dash, not an exception', () {
      expect(formatSessionTime('not a date'), '—');
      expect(formatSessionTime(null), '—');
      expect(formatSessionTime('2026-12-12T10:00:00Z'), isNot('—'));
    });

    test('missing fields never print "null"', () {
      expect(sessionText(null), '—');
      expect(sessionText('null'), '—');
      expect(sessionText('  '), '—');
      expect(sessionText('Neck'), 'Neck');
    });
  });

  group('session worklist table', () {
    final sessions = [
      {
        'anonymous_code': 'P-ROW1',
        'body_region': 'Chest / Heart',
        'pain_type': 'Sharp',
        'severity': 8,
        'risk_score': 1, // int on purpose
        'status': 'open',
        'created_at': '2026-12-12T08:00:00Z',
        'patient_age': 54,
        'patient_gender': 'female',
      },
      {
        'anonymous_code': 'P-ROW2',
        'body_region': null,
        'pain_type': null,
        'severity': null,
        'risk_score': null,
        'status': 'closed',
        'created_at': 'garbage',
      },
    ];

    testWidgets('wide: aligned columns with a header', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Map<String, dynamic>? opened;

      await tester.pumpWidget(_wrap(SessionTable(
        sessions: sessions,
        onOpen: (session) => opened = session,
      )));

      expect(find.text('PATIENT'), findsOneWidget);
      expect(find.text('RISK'), findsOneWidget);
      expect(find.text('P-ROW1'), findsOneWidget);
      expect(find.text('Chest / Heart · Sharp'), findsOneWidget);
      expect(find.text('8/10'), findsOneWidget);
      expect(find.text('54 yrs · female'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('P-ROW1'));
      expect(opened?['anonymous_code'], 'P-ROW1');
    });

    testWidgets('narrow: rows stack, no header, no overflow', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrap(
        SessionTable(sessions: sessions, onOpen: (_) {}),
        width: 380,
      ));

      expect(find.text('PATIENT'), findsNothing);
      expect(find.text('P-ROW1'), findsOneWidget);
      expect(find.text('Risk: '), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('summary strip reports taps and marks the selected figure',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var tapped = '';

    await tester.pumpWidget(_wrap(GhSummaryStrip(
      metrics: [
        GhMetric(label: 'Total', value: '12', onTap: () => tapped = 'total'),
        GhMetric(
          label: 'High risk',
          value: '3',
          tone: GhTone.danger,
          selected: true,
          onTap: () => tapped = 'high',
        ),
        const GhMetric(label: 'Patients', value: '9'),
      ],
    )));

    expect(find.text('12'), findsOneWidget);
    expect(find.text('High risk'), findsOneWidget);
    await tester.tap(find.text('3'));
    expect(tapped, 'high');
    expect(tester.takeException(), isNull);
  });
}
