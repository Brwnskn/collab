import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:intl/intl.dart';

import 'l10n/app_localizations.dart';

/// Every language the menus come in, each by its own name.
const appLanguages = {
  'bg': 'Български', 'cs': 'Čeština', 'da': 'Dansk', 'de': 'Deutsch', 'et': 'Eesti', 'el': 'Ελληνικά', 'en': 'English',
  'es': 'Español', 'fr': 'Français', 'ga': 'Gaeilge', 'hr': 'Hrvatski', 'it': 'Italiano', 'lv': 'Latviešu', 'lt': 'Lietuvių',
  'hu': 'Magyar', 'mt': 'Malti', 'nl': 'Nederlands', 'pl': 'Polski', 'pt': 'Português', 'ro': 'Română', 'sk': 'Slovenčina',
  'sl': 'Slovenščina', 'fi': 'Suomi', 'sv': 'Svenska', 'ar': 'العربية',
};

/// Flutter's own buttons do not come in every language, such as Maltese. Those few words stay in English.
class _InEnglish<T> extends LocalizationsDelegate<T> {
  const _InEnglish(this.real);
  final LocalizationsDelegate<T> real;
  @override
  bool isSupported(Locale locale) => !real.isSupported(locale);
  @override
  Future<T> load(Locale locale) => real.load(const Locale('en'));
  @override
  bool shouldReload(_InEnglish<T> old) => false;
}

/// English comes first, because the first one is what a device set to any other language gets.
final appLocales = [const Locale('en'), ...AppLocalizations.supportedLocales.where((l) => l.languageCode != 'en')];

const languageDelegates = <LocalizationsDelegate<dynamic>>[
  ...AppLocalizations.localizationsDelegates,
  FlutterQuillLocalizations.delegate,
  _InEnglish<MaterialLocalizations>(GlobalMaterialLocalizations.delegate),
  _InEnglish<CupertinoLocalizations>(GlobalCupertinoLocalizations.delegate),
  _InEnglish<WidgetsLocalizations>(GlobalWidgetsLocalizations.delegate),
  _InEnglish<FlutterQuillLocalizations>(FlutterQuillLocalizations.delegate),
];

String dateLanguage(BuildContext context) {
  final code = Localizations.localeOf(context).languageCode;
  return DateFormat.localeExists(code) ? code : 'en';
}

/// The monthly price, written the way the user's language writes money.
String priceWords(BuildContext context, int cents) {
  final code = Localizations.localeOf(context).languageCode;
  return NumberFormat.currency(locale: NumberFormat.localeExists(code) ? code : 'en', symbol: r'$', decimalDigits: 2).format(cents / 100);
}
