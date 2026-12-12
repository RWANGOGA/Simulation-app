import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'package:simtack/core/offline/passport_cipher.dart';
import 'package:simtack/core/offline/qr_passport.dart';
import 'package:simtack/features/dashboard/data/practitioner_analytics.dart';
import 'package:simtack/features/dashboard/ui/patient_overview_pane.dart';
import 'package:simtack/l10n/app_localizations.dart';

import 'support/offline_fixtures.dart';

Widget _wrap(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );

/// The payload on screen. `QrImageView` has no public `data` getter, so the
/// pane keys the widget by the exact string it draws.
String _qrData(WidgetTester tester) {
  final widget = tester.widget<QrImageView>(find.descendant(
    of: find.byKey(const Key('qr_code_display')),
    matching: find.byType(QrImageView),
  ));
  return (widget.key! as ValueKey<String>).value;
}

class _FakeWebViewPlatform extends WebViewPlatform
    with MockPlatformInterfaceMixin {
  @override
  PlatformWebViewController createPlatformWebViewController(
          PlatformWebViewControllerCreationParams params) =>
      _FakeWebViewController(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
          PlatformWebViewWidgetCreationParams params) =>
      _FakeWebViewWidget(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
          PlatformNavigationDelegateCreationParams params) =>
      _FakeNavigationDelegate(params);
}

class _FakeWebViewController extends PlatformWebViewController {
  _FakeWebViewController(super.params) : super.implementation();

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
      PlatformNavigationDelegate handler) async {}

  @override
  Future<void> addJavaScriptChannel(
      JavaScriptChannelParams javaScriptChannelParams) async {}
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params) : super.implementation();

  @override
  Future<void> setOnNavigationRequest(
      NavigationRequestCallback onNavigationRequest) async {}

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {}

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}

  @override
  Future<void> setOnWebResourceError(
      WebResourceErrorCallback onWebResourceError) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WebViewPlatform.instance = _FakeWebViewPlatform();

  setUp(() async {
    PractitionerAnalytics.instance.allowServer = false;
    await setUpOfflineWorld();
  });

  tearDown(() => PractitionerAnalytics.instance.allowServer = true);

  testWidgets('the practitioner can seal the latest visit into an offline QR',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final patient = await seedPatient();
    await fileReport(
      patientCode: patient.code,
      region: 'Chest / Heart',
      painType: 'Sharp',
      severity: 7,
      riskScore: 0.80,
    );

    await tester.pumpWidget(
        _wrap(PatientOverviewScreen(initialCode: patient.code)));
    await tester.pumpAndSettle();

    // Before: a pointer, honestly labelled as needing internet.
    expect(passportCarriesRecord(_qrData(tester)), isFalse);
    expect(find.text('Needs internet to open the report'), findsOneWidget);
    expect(find.byKey(const Key('offline_phrase')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('create_offline_card')));
    await tester.tap(find.byKey(const Key('create_offline_card')));
    // Sealing waits one frame and one timer tick, then runs key stretching, so
    // pump until the phrase is on screen rather than trusting one settle.
    for (var i = 0;
        i < 20 && find.byKey(const Key('offline_phrase')).evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    // After: the bytes carry the record, the phrase is shown, and the caption
    // follows the bytes.
    final data = _qrData(tester);
    expect(passportCarriesRecord(data), isTrue);
    expect(find.textContaining('opens without internet'), findsOneWidget);
    expect(find.byKey(const Key('create_offline_card')), findsNothing);

    final phrase = (tester
            .widget<SelectableText>(find.byKey(const Key('offline_phrase')))
            .textSpan!
            .children!
            .last as TextSpan)
        .text!;
    expect(phrase, hasLength(passportPhraseLength));

    // And it really opens with that phrase, offline, to this patient.
    final opened = openPassport(passportEnvelope(data)!, phrase);
    expect(opened.isOpened, isTrue);
    expect(opened.record!.values, contains(patient.code));
  });

  testWidgets('no button until the patient has a visit on this device',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        _wrap(const PatientOverviewScreen(initialCode: 'P-NOVISIT9')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('create_offline_card')), findsNothing);
  });
}
