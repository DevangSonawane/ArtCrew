// Every line the app shows goes through [tr]. English is the key, so the code
// stays readable; Hindi lives in l10n_hi.dart.
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'l10n_hi.dart';

class L10n {
  L10n._();

  /// 'en' or 'hi'. Set by AppState; the root widget rebuilds everything on a change.
  static String code = 'en';
  static bool get hindi => code == 'hi';

  static final _slot = RegExp(r'\{(\d+)\}');

  @visibleForTesting
  static String fill(String template, List<Object?> args) =>
      args.isEmpty ? template : template.replaceAllMapped(_slot, (m) => '${args[int.parse(m[1]!)]}');
}

/// [en] in the chosen language, with {0}, {1}… filled in from [args].
/// Text without a translation (names, messages from the server) is returned as it is.
///
/// Never use it on a value that is compared, stored or sent to the server:
/// keep those in English and translate where they are shown.
String tr(String en, [List<Object?> args = const []]) => L10n.fill(L10n.hindi ? hindiText[en] ?? en : en, args);

/// For English that means different things in different places ("Open": a button,
/// or a state). Hindi is looked up as "[place]|[en]" first, then as [en].
String trIn(String place, String en, [List<Object?> args = const []]) =>
    L10n.hindi && hindiText.containsKey('$place|$en') ? L10n.fill(hindiText['$place|$en']!, args) : tr(en, args);
