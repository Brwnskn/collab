import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
// The editor does not hand out its English words any other way.
// ignore: implementation_imports
import 'package:flutter_quill/src/l10n/generated/quill_localizations_en.dart';

/// The names of the writing editor's buttons, for languages where the editor itself has none or leaves them in English.
class EditorWords extends FlutterQuillLocalizationsEn {
  EditorWords(super.locale, this._words);
  final Map<String, String> _words;

  @override
  String get alignCenter => _words['alignCenter']!;
  @override
  String get alignJustify => _words['alignJustify']!;
  @override
  String get alignLeft => _words['alignLeft']!;
  @override
  String get alignRight => _words['alignRight']!;
  @override
  String get bold => _words['bold']!;
  @override
  String get bulletList => _words['bulletList']!;
  @override
  String get caseSensitive => _words['caseSensitive']!;
  @override
  String get clear => _words['clear']!;
  @override
  String get clearFormat => _words['clearFormat']!;
  @override
  String get close => _words['close']!;
  @override
  String get copy => _words['copy']!;
  @override
  String get cut => _words['cut']!;
  @override
  String get paste => _words['paste']!;
  @override
  String get findText => _words['findText']!;
  @override
  String get font => _words['font']!;
  @override
  String get fontFamily => _words['fontFamily']!;
  @override
  String get fontSize => _words['fontSize']!;
  @override
  String get headerStyle => _words['headerStyle']!;
  @override
  String get heading1 => '${_words['heading']} 1';
  @override
  String get heading2 => '${_words['heading']} 2';
  @override
  String get heading3 => '${_words['heading']} 3';
  @override
  String get heading4 => '${_words['heading']} 4';
  @override
  String get heading5 => '${_words['heading']} 5';
  @override
  String get heading6 => '${_words['heading']} 6';
  @override
  String get italic => _words['italic']!;
  @override
  String get moveToNextOccurrence => _words['moveToNextOccurrence']!;
  @override
  String get moveToPreviousOccurrence => _words['moveToPreviousOccurrence']!;
  @override
  String get normal => _words['normal']!;
  @override
  String get numberedList => _words['numberedList']!;
  @override
  String get redo => _words['redo']!;
  @override
  String get search => _words['search']!;
  @override
  String get searchSettings => _words['searchSettings']!;
  @override
  String get underline => _words['underline']!;
  @override
  String get undo => _words['undo']!;
  @override
  String get wholeWord => _words['wholeWord']!;
}

/// Comes before the editor's own words. Traditional Chinese is here because the editor would show Simplified for it.
class EditorWordsDelegate extends LocalizationsDelegate<FlutterQuillLocalizations> {
  const EditorWordsDelegate();
  static bool _traditional(Locale l) => l.languageCode == 'zh' && l.scriptCode == 'Hant';
  @override
  bool isSupported(Locale locale) => editorWords.containsKey(locale.languageCode) || _traditional(locale);
  @override
  Future<FlutterQuillLocalizations> load(Locale locale) async => _traditional(locale)
      ? await FlutterQuillLocalizations.delegate.load(const Locale('zh', 'TW'))
      : EditorWords(locale.languageCode, editorWords[locale.languageCode]!);
  @override
  bool shouldReload(EditorWordsDelegate old) => false;
}

const editorWords = <String, Map<String, String>>{
  'da': {
    'alignCenter': 'Centrer',
    'alignJustify': 'Lige margener',
    'alignLeft': 'Venstrejuster',
    'alignRight': 'Højrejuster',
    'bold': 'Fed',
    'bulletList': 'Punktopstilling',
    'caseSensitive': 'Skeln mellem store og små bogstaver',
    'clear': 'Ryd',
    'clearFormat': 'Ryd formatering',
    'close': 'Luk',
    'copy': 'Kopiér',
    'cut': 'Klip',
    'paste': 'Sæt ind',
    'findText': 'Find tekst',
    'font': 'Skrifttype',
    'fontFamily': 'Skrifttype',
    'fontSize': 'Skriftstørrelse',
    'headerStyle': 'Overskriftstype',
    'heading': 'Overskrift',
    'italic': 'Kursiv',
    'moveToNextOccurrence': 'Gå til næste',
    'moveToPreviousOccurrence': 'Gå til forrige',
    'normal': 'Normal',
    'numberedList': 'Nummereret liste',
    'redo': 'Gentag',
    'search': 'Søg',
    'searchSettings': 'Søgeindstillinger',
    'underline': 'Understreget',
    'undo': 'Fortryd',
    'wholeWord': 'Hele ord',
  },
  'et': {
    'alignCenter': 'Joonda keskele',
    'alignJustify': 'Rööpjoonda',
    'alignLeft': 'Joonda vasakule',
    'alignRight': 'Joonda paremale',
    'bold': 'Paks',
    'bulletList': 'Täpploend',
    'caseSensitive': 'Tõstutundlik',
    'clear': 'Tühjenda',
    'clearFormat': 'Eemalda vorming',
    'close': 'Sulge',
    'copy': 'Kopeeri',
    'cut': 'Lõika',
    'paste': 'Kleebi',
    'findText': 'Otsi teksti',
    'font': 'Kirjatüüp',
    'fontFamily': 'Kirjatüüp',
    'fontSize': 'Kirja suurus',
    'headerStyle': 'Pealkirja laad',
    'heading': 'Pealkiri',
    'italic': 'Kaldkiri',
    'moveToNextOccurrence': 'Järgmine vaste',
    'moveToPreviousOccurrence': 'Eelmine vaste',
    'normal': 'Tavaline',
    'numberedList': 'Nummerdatud loend',
    'redo': 'Tee uuesti',
    'search': 'Otsi',
    'searchSettings': 'Otsingu seaded',
    'underline': 'Allajoonitud',
    'undo': 'Võta tagasi',
    'wholeWord': 'Terve sõna',
  },
  'ga': {
    'alignCenter': 'Ailínigh sa lár',
    'alignJustify': 'Comhfhadaigh',
    'alignLeft': 'Ailínigh ar chlé',
    'alignRight': 'Ailínigh ar dheis',
    'bold': 'Trom',
    'bulletList': 'Liosta le hurchair',
    'caseSensitive': 'Cásíogair',
    'clear': 'Glan',
    'clearFormat': 'Glan an fhormáidiú',
    'close': 'Dún',
    'copy': 'Cóipeáil',
    'cut': 'Gearr',
    'paste': 'Greamaigh',
    'findText': 'Aimsigh téacs',
    'font': 'Cló',
    'fontFamily': 'Cló',
    'fontSize': 'Clómhéid',
    'headerStyle': 'Stíl ceannteidil',
    'heading': 'Ceannteideal',
    'italic': 'Iodálach',
    'moveToNextOccurrence': 'Téigh go dtí an chéad cheann eile',
    'moveToPreviousOccurrence': 'Téigh go dtí an ceann roimhe',
    'normal': 'Gnáth',
    'numberedList': 'Liosta uimhrithe',
    'redo': 'Athdhéan',
    'search': 'Cuardaigh',
    'searchSettings': 'Socruithe cuardaigh',
    'underline': 'Líne faoi',
    'undo': 'Cealaigh',
    'wholeWord': 'Focal iomlán',
  },
  'hi': {
    'alignCenter': 'बीच में करें',
    'alignJustify': 'दोनों ओर बराबर करें',
    'alignLeft': 'बाएँ करें',
    'alignRight': 'दाएँ करें',
    'bold': 'मोटा',
    'bulletList': 'बुलेट सूची',
    'caseSensitive': 'बड़े-छोटे अक्षरों का ध्यान रखें',
    'clear': 'हटाएँ',
    'clearFormat': 'फ़ॉर्मैट हटाएँ',
    'close': 'बंद करें',
    'copy': 'कॉपी करें',
    'cut': 'काटें',
    'paste': 'चिपकाएँ',
    'findText': 'शब्द ढूँढें',
    'font': 'फ़ॉन्ट',
    'fontFamily': 'फ़ॉन्ट',
    'fontSize': 'फ़ॉन्ट का आकार',
    'headerStyle': 'शीर्षक की शैली',
    'heading': 'शीर्षक',
    'italic': 'तिरछा',
    'moveToNextOccurrence': 'अगले पर जाएँ',
    'moveToPreviousOccurrence': 'पिछले पर जाएँ',
    'normal': 'सामान्य',
    'numberedList': 'क्रमांकित सूची',
    'redo': 'फिर से करें',
    'search': 'खोजें',
    'searchSettings': 'खोज की सेटिंग',
    'underline': 'रेखांकित',
    'undo': 'वापस लें',
    'wholeWord': 'पूरा शब्द',
  },
  'lt': {
    'alignCenter': 'Lygiuoti centre',
    'alignJustify': 'Lygiuoti abu kraštus',
    'alignLeft': 'Lygiuoti kairėje',
    'alignRight': 'Lygiuoti dešinėje',
    'bold': 'Pusjuodis',
    'bulletList': 'Ženklinamasis sąrašas',
    'caseSensitive': 'Skirti didžiąsias ir mažąsias raides',
    'clear': 'Valyti',
    'clearFormat': 'Valyti formatavimą',
    'close': 'Uždaryti',
    'copy': 'Kopijuoti',
    'cut': 'Iškirpti',
    'paste': 'Įklijuoti',
    'findText': 'Rasti tekstą',
    'font': 'Šriftas',
    'fontFamily': 'Šriftas',
    'fontSize': 'Šrifto dydis',
    'headerStyle': 'Antraštės stilius',
    'heading': 'Antraštė',
    'italic': 'Kursyvas',
    'moveToNextOccurrence': 'Eiti į kitą',
    'moveToPreviousOccurrence': 'Eiti į ankstesnį',
    'normal': 'Įprastas',
    'numberedList': 'Numeruotas sąrašas',
    'redo': 'Atlikti iš naujo',
    'search': 'Ieškoti',
    'searchSettings': 'Paieškos nustatymai',
    'underline': 'Pabrauktas',
    'undo': 'Anuliuoti',
    'wholeWord': 'Visas žodis',
  },
  'lv': {
    'alignCenter': 'Centrēt',
    'alignJustify': 'Izlīdzināt abas malas',
    'alignLeft': 'Līdzināt pa kreisi',
    'alignRight': 'Līdzināt pa labi',
    'bold': 'Treknraksts',
    'bulletList': 'Aizzīmju saraksts',
    'caseSensitive': 'Reģistrjutīgs',
    'clear': 'Notīrīt',
    'clearFormat': 'Notīrīt formatējumu',
    'close': 'Aizvērt',
    'copy': 'Kopēt',
    'cut': 'Izgriezt',
    'paste': 'Ielīmēt',
    'findText': 'Atrast tekstu',
    'font': 'Fonts',
    'fontFamily': 'Fonts',
    'fontSize': 'Fonta lielums',
    'headerStyle': 'Virsraksta stils',
    'heading': 'Virsraksts',
    'italic': 'Slīpraksts',
    'moveToNextOccurrence': 'Pāriet uz nākamo',
    'moveToPreviousOccurrence': 'Pāriet uz iepriekšējo',
    'normal': 'Parasts',
    'numberedList': 'Numurēts saraksts',
    'redo': 'Atcelt atsaukšanu',
    'search': 'Meklēt',
    'searchSettings': 'Meklēšanas iestatījumi',
    'underline': 'Pasvītrots',
    'undo': 'Atsaukt',
    'wholeWord': 'Viss vārds',
  },
  'mt': {
    'alignCenter': 'Iċċentra',
    'alignJustify': 'Allinja maż-żewġ naħat',
    'alignLeft': 'Allinja max-xellug',
    'alignRight': 'Allinja mal-lemin',
    'bold': 'Grassa',
    'bulletList': 'Lista bil-punti',
    'caseSensitive': 'Agħżel bejn ittri kbar u żgħar',
    'clear': 'Neħħi',
    'clearFormat': 'Neħħi l-format',
    'close': 'Agħlaq',
    'copy': 'Ikkopja',
    'cut': 'Aqta’',
    'paste': 'Waħħal',
    'findText': 'Sib test',
    'font': 'Font',
    'fontFamily': 'Font',
    'fontSize': 'Daqs tal-font',
    'headerStyle': 'Stil tal-intestatura',
    'heading': 'Intestatura',
    'italic': 'Korsiv',
    'moveToNextOccurrence': 'Mur għal li jmiss',
    'moveToPreviousOccurrence': 'Mur għal ta’ qabel',
    'normal': 'Normali',
    'numberedList': 'Lista nnumerata',
    'redo': 'Erġa’ agħmel',
    'search': 'Fittex',
    'searchSettings': 'Settings tat-tiftix',
    'underline': 'Sottolinjat',
    'undo': 'Ħassar l-aħħar bidla',
    'wholeWord': 'Kelma sħiħa',
  },
  'nl': {
    'alignCenter': 'Centreren',
    'alignJustify': 'Uitvullen',
    'alignLeft': 'Links uitlijnen',
    'alignRight': 'Rechts uitlijnen',
    'bold': 'Vet',
    'bulletList': 'Lijst met opsommingstekens',
    'caseSensitive': 'Hoofdlettergevoelig',
    'clear': 'Wissen',
    'clearFormat': 'Opmaak wissen',
    'close': 'Sluiten',
    'copy': 'Kopiëren',
    'cut': 'Knippen',
    'paste': 'Plakken',
    'findText': 'Tekst zoeken',
    'font': 'Lettertype',
    'fontFamily': 'Lettertype',
    'fontSize': 'Lettergrootte',
    'headerStyle': 'Kopstijl',
    'heading': 'Kop',
    'italic': 'Cursief',
    'moveToNextOccurrence': 'Naar volgende',
    'moveToPreviousOccurrence': 'Naar vorige',
    'normal': 'Normaal',
    'numberedList': 'Genummerde lijst',
    'redo': 'Opnieuw',
    'search': 'Zoeken',
    'searchSettings': 'Zoekinstellingen',
    'underline': 'Onderstrepen',
    'undo': 'Ongedaan maken',
    'wholeWord': 'Heel woord',
  },
  'pl': {
    'alignCenter': 'Wyśrodkuj',
    'alignJustify': 'Wyjustuj',
    'alignLeft': 'Wyrównaj do lewej',
    'alignRight': 'Wyrównaj do prawej',
    'bold': 'Pogrubienie',
    'bulletList': 'Lista punktowana',
    'caseSensitive': 'Uwzględniaj wielkość liter',
    'clear': 'Wyczyść',
    'clearFormat': 'Wyczyść formatowanie',
    'close': 'Zamknij',
    'copy': 'Kopiuj',
    'cut': 'Wytnij',
    'paste': 'Wklej',
    'findText': 'Znajdź tekst',
    'font': 'Czcionka',
    'fontFamily': 'Czcionka',
    'fontSize': 'Rozmiar czcionki',
    'headerStyle': 'Styl nagłówka',
    'heading': 'Nagłówek',
    'italic': 'Kursywa',
    'moveToNextOccurrence': 'Przejdź do następnego',
    'moveToPreviousOccurrence': 'Przejdź do poprzedniego',
    'normal': 'Normalny',
    'numberedList': 'Lista numerowana',
    'redo': 'Ponów',
    'search': 'Szukaj',
    'searchSettings': 'Ustawienia wyszukiwania',
    'underline': 'Podkreślenie',
    'undo': 'Cofnij',
    'wholeWord': 'Całe słowo',
  },
  'pt': {
    'alignCenter': 'Centrar',
    'alignJustify': 'Justificar',
    'alignLeft': 'Alinhar à esquerda',
    'alignRight': 'Alinhar à direita',
    'bold': 'Negrito',
    'bulletList': 'Lista com marcas',
    'caseSensitive': 'Distinguir maiúsculas de minúsculas',
    'clear': 'Limpar',
    'clearFormat': 'Limpar formatação',
    'close': 'Fechar',
    'copy': 'Copiar',
    'cut': 'Cortar',
    'paste': 'Colar',
    'findText': 'Procurar texto',
    'font': 'Tipo de letra',
    'fontFamily': 'Tipo de letra',
    'fontSize': 'Tamanho da letra',
    'headerStyle': 'Estilo do título',
    'heading': 'Título',
    'italic': 'Itálico',
    'moveToNextOccurrence': 'Ir para a seguinte',
    'moveToPreviousOccurrence': 'Ir para a anterior',
    'normal': 'Normal',
    'numberedList': 'Lista numerada',
    'redo': 'Refazer',
    'search': 'Procurar',
    'searchSettings': 'Definições da pesquisa',
    'underline': 'Sublinhado',
    'undo': 'Anular',
    'wholeWord': 'Palavra inteira',
  },
  'sl': {
    'alignCenter': 'Poravnaj na sredino',
    'alignJustify': 'Poravnaj obojestransko',
    'alignLeft': 'Poravnaj levo',
    'alignRight': 'Poravnaj desno',
    'bold': 'Krepko',
    'bulletList': 'Seznam z oznakami',
    'caseSensitive': 'Razlikuj velike in male črke',
    'clear': 'Počisti',
    'clearFormat': 'Počisti oblikovanje',
    'close': 'Zapri',
    'copy': 'Kopiraj',
    'cut': 'Izreži',
    'paste': 'Prilepi',
    'findText': 'Poišči besedilo',
    'font': 'Pisava',
    'fontFamily': 'Pisava',
    'fontSize': 'Velikost pisave',
    'headerStyle': 'Slog naslova',
    'heading': 'Naslov',
    'italic': 'Ležeče',
    'moveToNextOccurrence': 'Na naslednji zadetek',
    'moveToPreviousOccurrence': 'Na prejšnji zadetek',
    'normal': 'Navadno',
    'numberedList': 'Oštevilčen seznam',
    'redo': 'Uveljavi',
    'search': 'Išči',
    'searchSettings': 'Nastavitve iskanja',
    'underline': 'Podčrtano',
    'undo': 'Razveljavi',
    'wholeWord': 'Cela beseda',
  },
  'tr': {
    'alignCenter': 'Ortala',
    'alignJustify': 'İki yana yasla',
    'alignLeft': 'Sola hizala',
    'alignRight': 'Sağa hizala',
    'bold': 'Kalın',
    'bulletList': 'Madde işaretli liste',
    'caseSensitive': 'Büyük/küçük harfe duyarlı',
    'clear': 'Temizle',
    'clearFormat': 'Biçimi temizle',
    'close': 'Kapat',
    'copy': 'Kopyala',
    'cut': 'Kes',
    'paste': 'Yapıştır',
    'findText': 'Metin bul',
    'font': 'Yazı tipi',
    'fontFamily': 'Yazı tipi',
    'fontSize': 'Yazı boyutu',
    'headerStyle': 'Başlık stili',
    'heading': 'Başlık',
    'italic': 'İtalik',
    'moveToNextOccurrence': 'Sonrakine git',
    'moveToPreviousOccurrence': 'Öncekine git',
    'normal': 'Normal',
    'numberedList': 'Numaralı liste',
    'redo': 'Yinele',
    'search': 'Ara',
    'searchSettings': 'Arama ayarları',
    'underline': 'Altı çizili',
    'undo': 'Geri al',
    'wholeWord': 'Tam sözcük',
  },
};
