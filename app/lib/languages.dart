import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:intl/intl.dart';

import 'builtin_words.dart';
import 'l10n/app_localizations.dart';

/// Every language the menus come in, each by its own name.
const appLanguages = {
  'bg': 'Български', 'cs': 'Čeština', 'da': 'Dansk', 'de': 'Deutsch', 'et': 'Eesti', 'el': 'Ελληνικά', 'en': 'English',
  'es': 'Español', 'fr': 'Français', 'ga': 'Gaeilge', 'hr': 'Hrvatski', 'it': 'Italiano', 'lv': 'Latviešu', 'lt': 'Lietuvių',
  'hu': 'Magyar', 'mt': 'Malti', 'nl': 'Nederlands', 'pl': 'Polski', 'pt': 'Português', 'ro': 'Română', 'sk': 'Slovenčina',
  'sl': 'Slovenščina', 'fi': 'Suomi', 'sv': 'Svenska', 'tr': 'Türkçe', 'ar': 'العربية', 'bn': 'বাংলা', 'hi': 'हिन्दी', 'ja': '日本語', 'ru': 'Русский', 'uk': 'Українська',
  'zh': '简体中文', 'zh_Hant': '繁體中文',
};

/// Flutter's own buttons do not come in every language. Where they don't, the app has its own words for them.
/// Anything still missing after that stays in English.
class _InEnglish<T> extends LocalizationsDelegate<T> {
  const _InEnglish(this.real, [this.own = const {}]);
  final LocalizationsDelegate<T> real;
  final Map<String, T> own;
  @override
  bool isSupported(Locale locale) => !real.isSupported(locale);
  @override
  Future<T> load(Locale locale) async => own[locale.languageCode] ?? await real.load(const Locale('en'));
  @override
  bool shouldReload(_InEnglish<T> old) => false;
}

/// English comes first, because the first one is what a device set to any other language gets.
final appLocales = [const Locale('en'), ...AppLocalizations.supportedLocales.where((l) => l.languageCode != 'en')];

const languageDelegates = <LocalizationsDelegate<dynamic>>[
  ...AppLocalizations.localizationsDelegates,
  FlutterQuillLocalizations.delegate,
  _InEnglish<MaterialLocalizations>(GlobalMaterialLocalizations.delegate, {'mt': MalteseMaterial(), 'ga': IrishMaterial()}),
  _InEnglish<CupertinoLocalizations>(GlobalCupertinoLocalizations.delegate, {'mt': MalteseCupertino(), 'ga': IrishCupertino()}),
  _InEnglish<WidgetsLocalizations>(GlobalWidgetsLocalizations.delegate),
  _InEnglish<FlutterQuillLocalizations>(FlutterQuillLocalizations.delegate),
];

/// Chinese comes in two kinds of writing, so its name needs more than two letters.
Locale localeFor(String code) {
  final parts = code.split('_');
  return Locale.fromSubtags(languageCode: parts[0], scriptCode: parts.length > 1 ? parts[1] : null);
}

String codeOf(Locale l) =>
    l.languageCode == 'zh' && (l.scriptCode == 'Hant' || (l.scriptCode == null && const {'TW', 'HK', 'MO'}.contains(l.countryCode))) ? 'zh_Hant' : l.languageCode;

/// The language the app is showing now, as the word files name it.
String languageOf(BuildContext context) => codeOf(Localizations.localeOf(context));

String dateLanguage(BuildContext context) {
  final code = languageOf(context) == 'zh_Hant' ? 'zh_TW' : languageOf(context);
  return DateFormat.localeExists(code) ? code : 'en';
}

/// The monthly price, written the way the user's language writes money.
String priceWords(BuildContext context, int cents) {
  final code = dateLanguage(context);
  return NumberFormat.currency(locale: NumberFormat.localeExists(code) ? code : 'en', symbol: r'$', decimalDigits: 2).format(cents / 100);
}
