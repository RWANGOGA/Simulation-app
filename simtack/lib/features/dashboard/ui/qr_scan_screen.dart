import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/offline/passport_cipher.dart';
import '../../../core/offline/passport_phrase_input.dart';
import '../../../core/offline/passport_record.dart';
import '../../../core/offline/qr_passport.dart';
import '../../../core/theme/github_palette.dart';
import '../../../core/theme/app_tokens.dart';

/// Full-screen camera scanner for the patient's QR clinical passport
/// (blueprint section 2 — "Point camera to scan the patient's QR code").
///
/// Two payload families reach this camera and they are answered differently:
///
///   * a legacy report link ("<base>/#/report/P-XXXX") carries no record, so the
///     only thing to recover is the anonymous patient code, and the full report
///     still needs the network to open;
///   * a sealed passport ("ABP1:...") carries captured demographics and
///     submitted symptom details encrypted inside itself. It is opened with the
///     six-character phrase printed on the card, which works with no connection
///     at all. The record is shown from the decrypted bytes; the code it holds
///     is handed back so the practitioner can also open the full online report
///     if they have a connection.
///
/// The family is decided by the bytes ([passportCarriesRecord]), never by a guess
/// about what the patient meant to show.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  /// Extracts the patient anonymous code from any payload shape the app
  /// might produce:
  ///   * deep-link URL -> "https://rwangoga.github.io/Simulation-app/#/report/P-770043"
  ///   * localhost URL -> "http://localhost:5000/#/report/P-770043"
  ///   * plain code    -> "P-770043"
  /// Returns null when the payload contains no code (wrong QR).
  static String? extractPatientCode(String payload) {
    // Codes are generated as "P-" + uppercase Base36, so a single regex
    // covers every format above without URL parsing.
    final match = RegExp(r'P-[A-Z0-9]{4,}').firstMatch(payload);
    return match?.group(0);
  }

  /// True when the camera found an encrypted passport rather than a link.
  static bool isSealedPassport(String payload) =>
      passportCarriesRecord(payload);

  /// The single decision the scanner makes from a raw barcode and a phrase:
  /// what it yields is either a patient code to open, or a typed reason the
  /// scan did not succeed. Kept free of widgets so it can be tested directly.
  static ScanOutcome openScanned(String payload, String phrase) {
    if (!isSealedPassport(payload)) {
      final code = extractPatientCode(payload);
      return code == null
          ? const ScanOutcome.unrecognized()
          : ScanOutcome.online(code);
    }
    // The QR now carries a web link so generic scanners can open an unlock
    // page. This app's own scanner understands both shapes and decrypts the
    // same envelope, so old printed cards keep working.
    final envelope = passportEnvelope(payload)!;
    final opening = openPassport(envelope, phrase);
    if (opening.isOpened) {
      return ScanOutcome.offline(PassportRecord.fromMap(opening.record!),
          code: opening.record!['c'] as String?);
    }
    return ScanOutcome.rejected(opening.failure!);
  }

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

/// What a scan resolved to. The three states the practitioner can be told
/// about, and nothing in between: this is where a wrong phrase stops being a
/// silent failure and becomes a sentence.
class ScanOutcome {
  const ScanOutcome._(
      {this.code, this.record, this.failure, this.online = false});

  /// Legacy link: a code, but the record lives on a server.
  factory ScanOutcome.online(String code) =>
      ScanOutcome._(code: code, online: true);

  /// Sealed passport opened with the phrase: the record is already in hand.
  factory ScanOutcome.offline(PassportRecord record, {String? code}) =>
      ScanOutcome._(record: record, code: code ?? record.patientCode);

  const ScanOutcome.unrecognized() : this._();

  const ScanOutcome.rejected(PassportFailure failure)
      : this._(failure: failure);

  final String? code;
  final PassportRecord? record;
  final PassportFailure? failure;
  final bool online;

  bool get hasCode => code != null;
  bool get isOffline => record != null;
}

/// What the caller receives after a scan. The decrypted record is returned
/// alongside the code so a patient who is not on this device can still be
/// shown everything the card carried, with no server and no local lookup.
class QrScanResult {
  const QrScanResult({required this.code, this.record});

  final String code;
  final PassportRecord? record;

  bool get openedOffline => record != null;
}

class _QrScanScreenState extends State<QrScanScreen> {
  /// The browser decoder (@zxing/library 0.19.1), served with the app. By default
  /// mobile_scanner downloads it from unpkg.com, which fails with no connection
  /// and leaves the scanner blank on exactly the ward this feature is for.
  static const String webDecoderUrl = 'vendor/zxing-library-0.19.1.min.js';

  final MobileScannerController _controller = MobileScannerController();

  @override
  void initState() {
    super.initState();
    // Must run before the scanner starts; the first call wins.
    if (kIsWeb) {
      MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl(webDecoderUrl);
    }
  }

  // The camera fires a detection callback for every frame; without this
  // guard we would pop the route several times over.
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      // A legacy link needs no phrase: recover the code and hand it straight
      // back, which is exactly the behaviour that existed before the passport
      // was encrypted.
      if (!QrScanScreen.isSealedPassport(raw)) {
        final code = QrScanScreen.extractPatientCode(raw);
        if (code == null) continue; // ignore unrelated QRs
        _handled = true;
        _controller.stop();
        Navigator.of(context).pop(QrScanResult(code: code));
        return;
      }

      _handled = true;
      _controller.stop();
      _reviewSealedPassport(raw);
      return;
    }
  }

  /// Opens a sealed passport: ask for the phrase, decrypt, then show the record
  /// it carried. Only when a genuine code is recovered does the scan finish; a
  /// wrong phrase or a damaged card returns the practitioner to the camera
  /// rather than pretending the visit was read.
  Future<void> _reviewSealedPassport(String payload) async {
    final recovered = await showModalBottomSheet<QrScanResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PassportPhraseSheet(payload: payload),
    );
    if (!mounted) return;
    if (recovered != null) {
      Navigator.of(context).pop(recovered);
      return;
    }
    // Cancelled or refused — give the camera back so another card can be tried.
    _handled = false;
    _controller.start();
  }

  /// Offline entry point for a code copied from any scanner app. No camera,
  /// no network and no account are needed: the bytes are decrypted on device.
  Future<void> _pasteCode() async {
    _handled = true;
    _controller.stop();
    final pasted = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final field = TextEditingController();
        return AlertDialog(
          title: const Text('Paste a passport code'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'If your camera app only showed text, copy the whole code and '
                'paste it here. You will then enter the six letters printed '
                'under the QR.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: field,
                maxLines: 3,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Paste the full text your scanner showed',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(field.text.trim()),
              child: const Text('Continue'),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    if (pasted == null || pasted.isEmpty) {
      _handled = false;
      _controller.start();
      return;
    }
    if (passportCarriesRecord(pasted)) {
      await _reviewSealedPassport(pasted);
      return;
    }
    final patientCode = QrScanScreen.extractPatientCode(pasted);
    if (patientCode != null) {
      Navigator.of(context).pop(QrScanResult(code: patientCode));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('That code was not recognised'),
        content: const Text(
          'Copy all the text your scanner showed, then try again. If the '
          'patient has a card, scan its QR from inside the Simtack app instead.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    _handled = false;
    _controller.start();
  }

  /// Browsers only expose the camera on HTTPS (or localhost). A plain-http
  /// deployment fails with a generic error, so name the real cause.
  String _cameraErrorMessage(MobileScannerException error) {
    if (error.errorCode == MobileScannerErrorCode.permissionDenied) {
      return 'Camera permission denied. Allow camera access in system '
          'settings to scan patient QR codes.';
    }
    if (kIsWeb) {
      final host = Uri.base.host;
      final secure = Uri.base.scheme == 'https' ||
          host == 'localhost' ||
          host == '127.0.0.1';
      if (!secure) {
        return 'The camera only works on an https:// page. Open the app '
            'from its https address, or paste the scanned code instead.';
      }
    }
    return 'Could not start the camera (${error.errorCode}).';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: GhColors.headerBg(context),
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('Scan Patient QR',
            style: TextStyle(color: Colors.white)),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.paste, color: Colors.white),
            tooltip: 'Paste passport code',
            onPressed: _pasteCode,
          ),
          IconButton(
            icon: const Icon(Icons.flash_on, color: Colors.white),
            tooltip: 'Toggle torch',
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error, child) {
              // Permission denied / no camera — say why instead of a blank screen.
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _cameraErrorMessage(error),
                        style: const TextStyle(color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      // Without this the only way out of a dead camera view
                      // was the app bar's back arrow, which is easy to miss.
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          // Viewfinder frame + hint, purely visual guidance.
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.chip),
                border: Border.all(
                  color: GhColors.accent(context),
                  width: 2,
                ),
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 48,
            child: Text(
              'Point the camera at the patient\'s QR passport',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: AppFont.base),
            ),
          ),
        ],
      ),
    );
  }
}

/// The phrase-entry and offline-record step for a sealed passport.
///
/// It runs in two phases in one sheet: type the phrase, then read the record
/// the phrase unlocked. Keeping both in one route means the decrypted record is
/// never held while a second sheet is stacked on top of it, and a wrong phrase
/// stays on the same screen with the reason spelled out instead of closing and
/// losing what the practitioner was doing.
class _PassportPhraseSheet extends StatefulWidget {
  const _PassportPhraseSheet({required this.payload});

  final String payload;

  @override
  State<_PassportPhraseSheet> createState() => _PassportPhraseSheetState();
}

class _PassportPhraseSheetState extends State<_PassportPhraseSheet> {
  final TextEditingController _phrase = TextEditingController();
  PassportRecord? _record;
  String? _code;
  PassportFailure? _failure;

  /// See PassportUnlockScreen._busy: the key derivation is synchronous and
  /// takes long enough on the web that the sheet looked frozen without it.
  bool _busy = false;

  @override
  void dispose() {
    _phrase.dispose();
    super.dispose();
  }

  Future<void> _tryOpen() async {
    if (_busy) return;
    setState(() => _busy = true);
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final outcome = QrScanScreen.openScanned(widget.payload, _phrase.text);
    setState(() {
      _busy = false;
      _record = outcome.record;
      _code = outcome.code;
      _failure = outcome.failure;
    });
  }

  String _rejectMessage(PassportFailure failure) => switch (failure) {
        // A code that decrypts to nothing meaningful is damaged, not typed
        // wrong; the two need different instructions or a station gives up.
        PassportFailure.malformed =>
          'We could not read this code. Ask for a fresh card, or copy the full '
              'text from your scanner and paste it below.',
        PassportFailure.authenticationFailed =>
          'Those six letters do not match this card. Look under the QR on the '
              'patient\'s card and try again.',
        PassportFailure.notAPassport =>
          'This is not a patient passport. Scan the QR printed on the card.',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final opened = _record;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: opened == null ? _entryStep(theme) : _recordView(theme, opened),
    );
  }

  Widget _entryStep(ThemeData theme) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Unlock phrase',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            'Type the six letters printed under the patient\'s QR. No '
            'internet or account is needed — the record is inside this code.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phrase,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            maxLength: passportPhraseLength,
            inputFormatters: passportPhraseInputFormatters,
            decoration: InputDecoration(
              labelText: 'Unlock phrase',
              border: const OutlineInputBorder(),
              counterText: '',
              errorText: _failure == null ? null : _rejectMessage(_failure!),
            ),
            onSubmitted: (_) => _tryOpen(),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : _tryOpen,
                child: Text(_busy ? 'Unlocking…' : 'Open passport'),
              ),
            ],
          ),
        ],
      );

  Widget _recordView(ThemeData theme, PassportRecord record) {
    final bodySmall = theme.textTheme.bodySmall;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Record read offline',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Patient ${record.patientCode}',
              style: theme.textTheme.bodyMedium),
          if (record.tier != null)
            Text('Triage category: ${record.tier}',
                style: theme.textTheme.bodyMedium),
          if (record.escalationLevel != null)
            Text('Red flag: ${record.escalationLevel}', style: bodySmall),
          if (record.escalationInstruction != null)
            Text(
              'Action: ${record.escalationInstruction}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.bold,
              ),
            ),
          const SizedBox(height: 12),
          for (final point in record.points)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${point.bodyRegion} — ${point.severity}/10'
                '${point.painType.isEmpty ? '' : ' (${point.painType})'}',
                style: bodySmall,
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              const Spacer(),
              FilledButton(
                // Hands the recovered code back so the caller opens the full
                // report; without a connection the essentials above already
                // told the practitioner what they need to act on.
                onPressed: () => Navigator.of(context).pop(
                    QrScanResult(code: _code!, record: _record!)),
                child: const Text('Open Full Clinical Report'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
