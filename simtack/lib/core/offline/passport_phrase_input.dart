/// Keyboard handling for the six-letter passport unlock phrase.
///
/// Both phrase boxes used to filter input with `allow(RegExp(r'[A-Z]'))` and
/// rely on `TextCapitalization.characters` to make the keyboard type capitals.
/// That setting only reaches on-screen phone keyboards: on the web dashboard,
/// a laptop, or a phone with shift turned off, every lower-case letter was
/// dropped before it reached the box, so typing the phrase did nothing at all.
/// [normalisePassportPhrase] already accepted lower case — the filter threw the
/// letters away before it ever saw them.
library;

import 'package:flutter/services.dart';

import 'passport_cipher.dart';

/// Upper-cases what is typed or pasted, drops anything that cannot be part of
/// a phrase (spaces, dashes, digits), and stops at [passportPhraseLength].
class PassportPhraseFormatter extends TextInputFormatter {
  const PassportPhraseFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = normalisePassportPhrase(newValue.text);
    if (text.length > passportPhraseLength) {
      text = text.substring(0, passportPhraseLength);
    }
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// The formatters every phrase box uses, so the two screens cannot drift apart
/// again.
const List<TextInputFormatter> passportPhraseInputFormatters = [
  PassportPhraseFormatter(),
];
