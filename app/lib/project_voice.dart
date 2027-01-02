import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'languages.dart';
import 'ui.dart';

enum ProjectVoiceAction { projects, current, importZip, choose, review, send, saveAnswer, removeVersion, help }

class ProjectVoiceWords {
  const ProjectVoiceWords(this.title, this.phrases, this.instructions);
  final String title, instructions;
  final List<String> phrases;
}

const projectVoiceLanguages = <String, ProjectVoiceWords>{
  "en": ProjectVoiceWords("Workspace voice commands", ["Open projects", "Open current project", "Import ZIP", "Choose project files", "Review project files", "Send project files", "Save last AI answer", "Remove project version", "Workspace Help"], "Open Workspace voice commands from the plus menu. Speak one listed phrase using the microphone, or enter it using your keyboard's dictation. Check the recognized text and tap the action button. Choose or review opens the picker; nothing is sent until you confirm Send. Remove asks you to select a version and confirm. The built-in microphone uses only an installed local ear; if unavailable, type or use your device dictation. Device dictation may have its own privacy rules. The Listen button reads this Help aloud."),
  "ar": ProjectVoiceWords("أوامر المشروع الصوتية", ["افتح المشاريع", "افتح المشروع الحالي", "استورد ZIP", "اختر ملفات المشروع", "راجع ملفات المشروع", "أرسل ملفات المشروع", "احفظ آخر إجابة", "أزل نسخة المشروع", "مساعدة المشروع"], "افتح أوامر المشروع الصوتية من قائمة الزائد. انطق عبارة من القائمة بالميكروفون أو أدخلها بإملاء لوحة المفاتيح. تحقق من النص واضغط زر التنفيذ. الاختيار والمراجعة يفتحان منتقي الملفات؛ لا إرسال قبل تأكيدك. الإزالة تتطلب تحديد نسخة وتأكيدها. الميكروفون المدمج يستخدم التعرف المحلي المثبت فقط؛ إن لم يتوفر فاكتب أو استخدم إملاء الجهاز وفق قواعد خصوصيته. يقرأ زر الاستماع هذه المساعدة."),
  "bg": ProjectVoiceWords("Гласови команди за проекта", ["Отвори проектите", "Отвори текущия проект", "Импортирай ZIP", "Избери проектни файлове", "Прегледай проектни файлове", "Изпрати проектни файлове", "Запази последния отговор", "Премахни версия на проекта", "Помощ за проекта"], "Отвори гласовите команди от менюто плюс. Кажи фраза от списъка или я въведи чрез диктовка на клавиатурата. Провери разпознатия текст и натисни бутона за действие. Изборът и прегледът отварят файловия избор; изпращане става само след потвърждение. Премахването изисква избор и потвърждение. Микрофонът използва само инсталирано локално разпознаване; иначе пиши или използвай диктовката на устройството с неговите правила за поверителност. Слушай чете помощта."),
  "bn": ProjectVoiceWords("প্রকল্পের ভয়েস কমান্ড", ["প্রকল্পগুলো খোলো", "বর্তমান প্রকল্প খোলো", "ZIP আমদানি করো", "প্রকল্পের ফাইল বাছো", "প্রকল্পের ফাইল পর্যালোচনা করো", "প্রকল্পের ফাইল পাঠাও", "শেষ উত্তর সংরক্ষণ করো", "প্রকল্পের সংস্করণ সরাও", "প্রকল্পের সাহায্য"], "প্লাস মেনু থেকে ভয়েস কমান্ড খোলো। তালিকার বাক্য মাইক্রোফোনে বলো বা কিবোর্ডের ডিক্টেশন দিয়ে লেখো। চিনে নেওয়া লেখা যাচাই করে কাজের বোতাম চাপো। বাছাই বা পর্যালোচনায় ফাইল বাছাই খুলবে; পাঠানোর আগে নিশ্চিত করতে হবে। সরানোর জন্য সংস্করণ বেছে নিশ্চিত করো। মাইক্রোফোন শুধু ইনস্টল করা স্থানীয় শ্রবণ ব্যবহার করে; না থাকলে টাইপ করো বা ডিভাইসের নিজস্ব গোপনীয়তার নিয়মসহ ডিক্টেশন ব্যবহার করো। শুনুন বোতামে সাহায্য পড়া হয়। কোনো শব্দ ভুল শোনা গেলে অ্যাপ কাছাকাছি একটি কমান্ড আলাদা করে দেখায়; সেটি ঠিক হলে বেছে নাও, না হলে আবার বলো।"),
  "cs": ProjectVoiceWords("Hlasové příkazy projektu", ["Otevři projekty", "Otevři aktuální projekt", "Importuj ZIP", "Vyber soubory projektu", "Zkontroluj soubory projektu", "Pošli soubory projektu", "Ulož poslední odpověď", "Odeber verzi projektu", "Nápověda projektu"], "Otevři hlasové příkazy v nabídce plus. Vyslov frázi ze seznamu nebo ji zadej diktováním klávesnice. Zkontroluj text a stiskni tlačítko akce. Výběr a kontrola otevřou výběr souborů; nic se neodešle bez potvrzení. Odebrání vyžaduje výběr verze a potvrzení. Mikrofon používá jen nainstalované místní rozpoznávání; jinak piš nebo použij diktování zařízení s jeho vlastními pravidly soukromí. Poslech přečte tuto nápovědu."),
  "da": ProjectVoiceWords("Projektets stemmekommandoer", ["Åbn projekter", "Åbn aktuelt projekt", "Importer ZIP", "Vælg projektfiler", "Gennemgå projektfiler", "Send projektfiler", "Gem seneste svar", "Fjern projektversion", "Projekthjælp"], "Åbn stemmekommandoer i plusmenuen. Sig en frase fra listen eller indtast den med tastaturets diktering. Kontrollér teksten og tryk på handlingsknappen. Valg og gennemgang åbner filvælgeren; intet sendes uden bekræftelse. Fjernelse kræver valg af version og bekræftelse. Mikrofonen bruger kun installeret lokal genkendelse; ellers skriv eller brug enhedens diktering med dens egne privatlivsvilkår. Lyt læser hjælpen højt."),
  "de": ProjectVoiceWords("Sprachbefehle für Projekte", ["Projekte öffnen", "Aktuelles Projekt öffnen", "ZIP importieren", "Projektdateien auswählen", "Projektdateien prüfen", "Projektdateien senden", "Letzte Antwort speichern", "Projektversion entfernen", "Projekthilfe"], "Öffne die Sprachbefehle im Plusmenü. Sprich eine angezeigte Phrase ins Mikrofon oder nutze die Tastaturdiktierfunktion. Prüfe den erkannten Text und tippe auf die Aktionstaste. Auswählen und Prüfen öffnen die Dateiauswahl; nichts wird ohne Sendebestätigung übertragen. Entfernen verlangt Versionsauswahl und Bestätigung. Das Mikrofon nutzt nur installierte lokale Erkennung; sonst tippe oder nutze die Gerätediktierfunktion mit deren Datenschutzregeln. Anhören liest diese Hilfe vor."),
  "el": ProjectVoiceWords("Φωνητικές εντολές έργου", ["Άνοιξε έργα", "Άνοιξε τρέχον έργο", "Εισαγωγή ZIP", "Επίλεξε αρχεία έργου", "Έλεγξε αρχεία έργου", "Στείλε αρχεία έργου", "Αποθήκευσε τελευταία απάντηση", "Αφαίρεσε έκδοση έργου", "Βοήθεια έργου"], "Άνοιξε τις φωνητικές εντολές από το μενού συν. Πες μία φράση από τη λίστα ή χρησιμοποίησε την υπαγόρευση του πληκτρολογίου. Έλεγξε το κείμενο και πάτησε το κουμπί ενέργειας. Η επιλογή και ο έλεγχος ανοίγουν τον επιλογέα αρχείων· τίποτα δεν αποστέλλεται χωρίς επιβεβαίωση. Η αφαίρεση απαιτεί επιλογή έκδοσης και επιβεβαίωση. Το μικρόφωνο χρησιμοποιεί μόνο εγκατεστημένη τοπική αναγνώριση· αλλιώς πληκτρολόγησε ή χρησιμοποίησε την υπαγόρευση της συσκευής με τους δικούς της κανόνες απορρήτου. Η ακρόαση διαβάζει αυτή τη βοήθεια."),
  "es": ProjectVoiceWords("Comandos de voz del proyecto", ["Abre proyectos", "Abre el proyecto actual", "Importa ZIP", "Elige archivos del proyecto", "Revisa archivos del proyecto", "Envía archivos del proyecto", "Guarda la última respuesta", "Elimina versión del proyecto", "Ayuda del proyecto"], "Abre los comandos de voz desde el menú más. Di una frase de la lista o introdúcela con el dictado del teclado. Comprueba el texto reconocido y pulsa el botón de acción. Elegir o revisar abre el selector; no se envía nada sin confirmar. Eliminar exige elegir una versión y confirmar. El micrófono solo usa reconocimiento local instalado; si falta, escribe o usa el dictado del dispositivo con sus propias reglas de privacidad. Escuchar lee esta ayuda."),
  "et": ProjectVoiceWords("Projekti häälkäsklused", ["Ava projektid", "Ava praegune projekt", "Impordi ZIP", "Vali projektifailid", "Vaata projektifailid üle", "Saada projektifailid", "Salvesta viimane vastus", "Eemalda projekti versioon", "Projekti abi"], "Ava häälkäsklused plussmenüüst. Ütle loendis olev fraas või sisesta see klaviatuuri dikteerimisega. Kontrolli tuvastatud teksti ja vajuta toimingunuppu. Valimine ja ülevaatus avavad failivalija; midagi ei saadeta ilma kinnituseta. Eemaldamine nõuab versiooni valimist ja kinnitamist. Mikrofon kasutab ainult paigaldatud kohalikku tuvastust; muidu tipi või kasuta seadme dikteerimist selle privaatsusreeglitega. Kuula loeb abi ette."),
  "fi": ProjectVoiceWords("Projektin äänikomennot", ["Avaa projektit", "Avaa nykyinen projekti", "Tuo ZIP", "Valitse projektitiedostot", "Tarkista projektitiedostot", "Lähetä projektitiedostot", "Tallenna viimeisin vastaus", "Poista projektiversio", "Projektin ohje"], "Avaa äänikomennot plusvalikosta. Sano luettelon lause tai käytä näppäimistön sanelua. Tarkista tunnistettu teksti ja paina toimintopainiketta. Valinta ja tarkistus avaavat tiedostovalitsimen; mitään ei lähetetä ilman vahvistusta. Poisto vaatii version valinnan ja vahvistuksen. Mikrofoni käyttää vain asennettua paikallista tunnistusta; muuten kirjoita tai käytä laitteen sanelua sen tietosuojasäännöillä. Kuuntele lukee ohjeen ääneen."),
  "fr": ProjectVoiceWords("Commandes vocales du projet", ["Ouvre les projets", "Ouvre le projet actuel", "Importe un ZIP", "Choisis les fichiers du projet", "Vérifie les fichiers du projet", "Envoie les fichiers du projet", "Enregistre la dernière réponse", "Supprime une version du projet", "Aide du projet"], "Ouvre les commandes vocales dans le menu plus. Prononce une phrase affichée ou utilise la dictée du clavier. Vérifie le texte reconnu et appuie sur le bouton d’action. Choisir ou vérifier ouvre le sélecteur ; rien n’est envoyé sans confirmation. Supprimer demande de choisir une version et de confirmer. Le microphone utilise uniquement la reconnaissance locale installée ; sinon saisis le texte ou utilise la dictée de l’appareil selon ses règles de confidentialité. Écouter lit cette aide."),
  "ga": ProjectVoiceWords("Orduithe gutha tionscadail", ["Oscail tionscadail", "Oscail an tionscadal reatha", "Iompórtáil ZIP", "Roghnaigh comhaid tionscadail", "Athbhreithnigh comhaid tionscadail", "Seol comhaid tionscadail", "Sábháil an freagra deireanach", "Bain leagan tionscadail", "Cabhair tionscadail"], "Tapáil an cnaipe móide, ansin “Orduithe gutha tionscadail”. Roghnaigh ordú ón liosta. Abair nó clóscríobh é agus seiceáil an téacs sula leanann tú ar aghaidh. Ní sheoltar comhaid ná ní scriostar leagan gan deimhniú. Úsáidtear aitheantas áitiúil suiteáilte amháin; is féidir deachtú an ghléis a úsáid faoi rialacha príobháideachais an ghléis. Osclaíonn “Roghnaigh” agus “Athbhreithnigh” liosta na gcomhad. Nuair a bhaineann tú leagan, roghnaíonn tú ar dtús é."),
  "hi": ProjectVoiceWords("प्रोजेक्ट के वॉइस कमांड", ["प्रोजेक्ट खोलें", "वर्तमान प्रोजेक्ट खोलें", "ZIP आयात करें", "प्रोजेक्ट फ़ाइलें चुनें", "प्रोजेक्ट फ़ाइलों की समीक्षा करें", "प्रोजेक्ट फ़ाइलें भेजें", "अंतिम जवाब सहेजें", "प्रोजेक्ट संस्करण हटाएँ", "प्रोजेक्ट सहायता"], "प्लस बटन पर टैप करें, फिर “प्रोजेक्ट के वॉइस कमांड”। सूची से कमांड बोलें या लिखें। आगे बढ़ने से पहले पहचाना गया टेक्स्ट जाँचें। फ़ाइल भेजने और संस्करण हटाने के लिए पुष्टि आवश्यक है। माइक्रोफ़ोन केवल स्थापित स्थानीय पहचान का उपयोग करता है; अन्यथा डिवाइस की गोपनीयता शर्तों के अनुसार डिक्टेशन या टाइपिंग करें। चुनने और समीक्षा करने से फ़ाइलों की सूची खुलती है। हटाने के लिए पहले संस्करण चुनें।"),
  "hr": ProjectVoiceWords("Glasovne naredbe projekta", ["Otvori projekte", "Otvori trenutni projekt", "Uvezi ZIP", "Odaberi datoteke projekta", "Pregledaj datoteke projekta", "Pošalji datoteke projekta", "Spremi posljednji odgovor", "Ukloni verziju projekta", "Pomoć za projekt"], "Dodirni gumb plus, zatim „Glasovne naredbe projekta“. Izgovori ili upiši naredbu s popisa pa provjeri tekst prije nastavka. Slanje datoteka i uklanjanje verzije traže potvrdu. Mikrofon koristi samo instalirano lokalno prepoznavanje; inače koristi tipkanje ili diktiranje uređaja prema njegovim pravilima privatnosti. Odabir i pregled otvaraju popis datoteka. Kod uklanjanja najprije odaberi verziju."),
  "hu": ProjectVoiceWords("Projekt hangparancsok", ["Projektek megnyitása", "Aktuális projekt megnyitása", "ZIP importálása", "Projektfájlok kiválasztása", "Projektfájlok ellenőrzése", "Projektfájlok küldése", "Utolsó válasz mentése", "Projektverzió eltávolítása", "Projekt súgó"], "Koppints a plusz gombra, majd erre: „Projekt hangparancsok”. Mondd ki vagy írd be a listában szereplő parancsot, majd ellenőrizd a szöveget. Küldéshez és eltávolításhoz megerősítés szükséges. A mikrofon csak telepített helyi felismerést használ; egyébként gépelj vagy használd az eszköz diktálását annak adatvédelmi szabályai szerint. A kiválasztás és az ellenőrzés megnyitja a fájlok listáját. Eltávolításkor előbb válaszd ki a verziót."),
  "it": ProjectVoiceWords("Comandi vocali del progetto", ["Apri i progetti", "Apri il progetto corrente", "Importa ZIP", "Seleziona i file del progetto", "Rivedi i file del progetto", "Invia i file del progetto", "Salva l'ultima risposta", "Rimuovi una versione del progetto", "Aiuto del progetto"], "Tocca il pulsante più, poi “Comandi vocali del progetto”. Pronuncia o scrivi un comando dell'elenco e controlla il testo prima di continuare. Invio e rimozione richiedono conferma. Il microfono usa solo il riconoscimento locale installato; altrimenti digita o usa la dettatura del dispositivo secondo le sue regole sulla privacy. Seleziona e Rivedi aprono l’elenco dei file. Per rimuovere, scegli prima la versione."),
  "ja": ProjectVoiceWords("プロジェクト音声コマンド", ["プロジェクトを開く", "現在のプロジェクトを開く", "ZIPを取り込む", "プロジェクトファイルを選ぶ", "プロジェクトファイルを確認する", "プロジェクトファイルを送る", "最後の回答を保存する", "プロジェクトの版を削除する", "プロジェクトのヘルプ"], "プラスボタン、「プロジェクト音声コマンド」の順にタップします。一覧のコマンドを話すか入力し、認識された文字を確認してから進んでください。送信と削除には確認が必要です。マイクはインストール済みの端末内認識のみを使います。それ以外は入力するか、端末のプライバシー規則に従って音声入力を使ってください。選ぶ操作と確認の操作では、ファイルの一覧が開きます。削除するときは、先に版を選びます。"),
  "lt": ProjectVoiceWords("Projekto balso komandos", ["Atidaryk projektus", "Atidaryk dabartinį projektą", "Importuok ZIP", "Pasirink projekto failus", "Peržiūrėk projekto failus", "Siųsk projekto failus", "Išsaugok paskutinį atsakymą", "Pašalink projekto versiją", "Projekto pagalba"], "Paliesk pliuso mygtuką, tada „Projekto balso komandos“. Pasakyk arba įrašyk komandą iš sąrašo ir patikrink tekstą prieš tęsiant. Siuntimui ir pašalinimui reikia patvirtinimo. Mikrofonas naudoja tik įdiegtą vietinį atpažinimą; kitu atveju rašyk arba naudok įrenginio diktavimą pagal jo privatumo taisykles. Pasirinkimas ir peržiūra atveria failų sąrašą. Šalindamas pirmiausia pasirink versiją."),
  "lv": ProjectVoiceWords("Projekta balss komandas", ["Atver projektus", "Atver pašreizējo projektu", "Importē ZIP", "Izvēlies projekta failus", "Pārskati projekta failus", "Sūti projekta failus", "Saglabā pēdējo atbildi", "Noņem projekta versiju", "Projekta palīdzība"], "Pieskaries plusa pogai, tad “Projekta balss komandas”. Pasaki vai ieraksti komandu no saraksta un pārbaudi tekstu pirms turpināšanas. Sūtīšanai un noņemšanai vajadzīgs apstiprinājums. Mikrofons izmanto tikai instalētu vietējo atpazīšanu; citādi raksti vai izmanto ierīces diktēšanu atbilstoši tās privātuma noteikumiem. Izvēle un pārskatīšana atver failu sarakstu. Lai noņemtu, vispirms izvēlies versiju."),
  "mt": ProjectVoiceWords("Kmandi bil-vuċi tal-proġett", ["Iftaħ il-proġetti", "Iftaħ il-proġett kurrenti", "Importa ZIP", "Agħżel il-fajls tal-proġett", "Irrevedi l-fajls tal-proġett", "Ibgħat il-fajls tal-proġett", "Issejvja l-aħħar tweġiba", "Neħħi verżjoni tal-proġett", "Għajnuna tal-proġett"], "Agħfas il-buttuna plus, imbagħad “Kmandi bil-vuċi tal-proġett”. Għid jew ikteb kmand mil-lista u ċċekkja t-test qabel tkompli. It-trażmissjoni u t-tneħħija jeħtieġu konferma. Il-mikrofonu juża biss rikonoxximent lokali installat; inkella ikteb jew uża d-dettatura tal-apparat skont ir-regoli tal-privatezza tiegħu. L-għażla u r-reviżjoni jiftħu l-lista tal-fajls. Biex tneħħi, l-ewwel agħżel il-verżjoni."),
  "nl": ProjectVoiceWords("Projectspraakopdrachten", ["Open projecten", "Open het huidige project", "Importeer ZIP", "Kies projectbestanden", "Controleer projectbestanden", "Verstuur projectbestanden", "Bewaar het laatste antwoord", "Verwijder een projectversie", "Projecthulp"], "Tik op de plusknop, dan op ‘Projectspraakopdrachten’. Spreek of typ een opdracht uit de lijst en controleer de tekst voor je verdergaat. Versturen en verwijderen vragen bevestiging. De microfoon gebruikt alleen geïnstalleerde lokale herkenning; typ anders of gebruik dicteren volgens het privacybeleid van je apparaat. Kiezen en controleren openen de lijst met bestanden. Bij verwijderen kies je eerst de versie."),
  "pl": ProjectVoiceWords("Polecenia głosowe projektu", ["Otwórz projekty", "Otwórz bieżący projekt", "Importuj ZIP", "Wybierz pliki projektu", "Przejrzyj pliki projektu", "Wyślij pliki projektu", "Zapisz ostatnią odpowiedź", "Usuń wersję projektu", "Pomoc projektu"], "Stuknij przycisk plus, potem „Polecenia głosowe projektu”. Powiedz lub wpisz polecenie z listy i sprawdź tekst przed kontynuacją. Wysyłanie i usuwanie wymagają potwierdzenia. Mikrofon używa tylko zainstalowanego lokalnego rozpoznawania; inaczej pisz lub użyj dyktowania zgodnie z zasadami prywatności urządzenia. Wybieranie i przeglądanie otwierają listę plików. Przy usuwaniu najpierw wybierz wersję."),
  "pt": ProjectVoiceWords("Comandos de voz do projeto", ["Abrir projetos", "Abrir projeto atual", "Importar ZIP", "Selecionar ficheiros do projeto", "Rever ficheiros do projeto", "Enviar ficheiros do projeto", "Guardar última resposta", "Remover versão do projeto", "Ajuda do projeto"], "Toca no botão mais, depois em “Comandos de voz do projeto”. Diz ou escreve um comando da lista e verifica o texto antes de continuar. Enviar e remover exigem confirmação. O microfone usa apenas reconhecimento local instalado; caso contrário escreve ou usa o ditado do dispositivo segundo as suas regras de privacidade. Selecionar e rever abrem a lista de ficheiros. Para remover, escolhe primeiro a versão."),
  "ro": ProjectVoiceWords("Comenzi vocale pentru proiect", ["Deschide proiectele", "Deschide proiectul curent", "Importă ZIP", "Alege fișierele proiectului", "Verifică fișierele proiectului", "Trimite fișierele proiectului", "Salvează ultimul răspuns", "Elimină o versiune a proiectului", "Ajutor pentru proiect"], "Atinge butonul plus, apoi „Comenzi vocale pentru proiect”. Rostește sau scrie o comandă din listă și verifică textul înainte de a continua. Trimiterea și eliminarea cer confirmare. Microfonul folosește doar recunoașterea locală instalată; altfel scrie sau folosește dictarea dispozitivului conform regulilor sale de confidențialitate. Alegerea și verificarea deschid lista de fișiere. La eliminare, alege mai întâi versiunea."),
  "ru": ProjectVoiceWords("Голосовые команды проекта", ["Открой проекты", "Открой текущий проект", "Импортируй ZIP", "Выбери файлы проекта", "Проверь файлы проекта", "Отправь файлы проекта", "Сохрани последний ответ", "Удали версию проекта", "Помощь по проекту"], "Нажмите кнопку плюс, затем «Голосовые команды проекта». Произнесите или введите команду из списка и проверьте текст перед продолжением. Отправка и удаление требуют подтверждения. Микрофон использует только установленное локальное распознавание; иначе вводите текст или используйте диктовку устройства согласно его правилам конфиденциальности. Выбор и проверка открывают список файлов. При удалении сначала выберите версию."),
  "sk": ProjectVoiceWords("Hlasové príkazy projektu", ["Otvor projekty", "Otvor aktuálny projekt", "Importuj ZIP", "Vyber súbory projektu", "Skontroluj súbory projektu", "Odošli súbory projektu", "Ulož poslednú odpoveď", "Odstráň verziu projektu", "Pomoc projektu"], "Ťukni na tlačidlo plus, potom na „Hlasové príkazy projektu“. Vyslov alebo napíš príkaz zo zoznamu a pred pokračovaním skontroluj text. Odoslanie a odstránenie vyžadujú potvrdenie. Mikrofón používa iba nainštalované miestne rozpoznávanie; inak píš alebo použi diktovanie zariadenia podľa jeho pravidiel súkromia. Výber a kontrola otvoria zoznam súborov. Pri odstraňovaní najprv vyber verziu."),
  "sl": ProjectVoiceWords("Glasovni ukazi projekta", ["Odpri projekte", "Odpri trenutni projekt", "Uvozi ZIP", "Izberi datoteke projekta", "Preglej datoteke projekta", "Pošlji datoteke projekta", "Shrani zadnji odgovor", "Odstrani različico projekta", "Pomoč projekta"], "Tapni gumb plus, nato »Glasovni ukazi projekta«. Izgovori ali vpiši ukaz s seznama in preveri besedilo pred nadaljevanjem. Pošiljanje in odstranjevanje zahtevata potrditev. Mikrofon uporablja samo nameščeno lokalno prepoznavanje; sicer piši ali uporabi narekovanje naprave po njenih pravilih zasebnosti. Izbira in pregled odpreta seznam datotek. Pri odstranjevanju najprej izberi različico."),
  "sv": ProjectVoiceWords("Projektets röstkommandon", ["Öppna projekt", "Öppna aktuellt projekt", "Importera ZIP", "Välj projektfiler", "Granska projektfiler", "Skicka projektfiler", "Spara senaste svaret", "Ta bort projektversion", "Projekthjälp"], "Tryck på plusknappen, sedan ”Projektets röstkommandon”. Säg eller skriv ett kommando från listan och kontrollera texten innan du fortsätter. Skicka och ta bort kräver bekräftelse. Mikrofonen använder endast installerad lokal igenkänning; skriv annars eller använd enhetens diktering enligt dess integritetsregler. Välj och Granska öppnar fillistan. När du tar bort väljer du först versionen."),
  "tr": ProjectVoiceWords("Proje sesli komutları", ["Projeleri aç", "Geçerli projeyi aç", "ZIP içe aktar", "Proje dosyalarını seç", "Proje dosyalarını incele", "Proje dosyalarını gönder", "Son yanıtı kaydet", "Proje sürümünü kaldır", "Proje yardımı"], "Artı düğmesine, sonra “Proje sesli komutları” seçeneğine dokun. Listeden bir komutu söyle veya yaz ve devam etmeden önce metni kontrol et. Gönderme ve kaldırma onay gerektirir. Mikrofon yalnızca kurulu yerel tanımayı kullanır; aksi halde yaz veya cihazın gizlilik kurallarına uygun dikteyi kullan. Seçme ve inceleme dosya listesini açar. Kaldırırken önce sürümü seç."),
  "uk": ProjectVoiceWords("Голосові команди проєкту", ["Відкрий проєкти", "Відкрий поточний проєкт", "Імпортуй ZIP", "Вибери файли проєкту", "Перевір файли проєкту", "Надішли файли проєкту", "Збережи останню відповідь", "Видали версію проєкту", "Допомога проєкту"], "Натисніть кнопку плюс, потім «Голосові команди проєкту». Промов або введи команду зі списку та перевір текст перед продовженням. Надсилання й видалення потребують підтвердження. Мікрофон використовує лише встановлене локальне розпізнавання; інакше вводь текст або користуйся диктуванням пристрою за його правилами приватності. Вибір і перевірка відкривають список файлів. Під час видалення спочатку виберіть версію."),
  "zh": ProjectVoiceWords("项目语音命令", ["打开项目列表", "打开当前项目", "导入ZIP", "选择项目文件", "审查项目文件", "发送项目文件", "保存最后的回答", "移除项目版本", "项目帮助"], "点按加号按钮，再点按“项目语音命令”。说出或输入列表中的命令，继续前请检查识别的文字。发送与移除需要确认。麦克风仅使用已安装的本地识别；否则请打字或按照设备隐私规则使用听写。选择和审查会打开文件列表。移除时请先选择版本。"),
  "zh_Hant": ProjectVoiceWords("專案語音命令", ["開啟專案列表", "開啟目前專案", "匯入ZIP", "選擇專案檔案", "審查專案檔案", "傳送專案檔案", "儲存最後的回答", "移除專案版本", "專案說明"], "點按加號按鈕，再點按「專案語音命令」。說出或輸入清單中的命令，繼續前請檢查辨識文字。傳送與移除需要確認。麥克風僅使用已安裝的本機辨識；否則請打字或依裝置的隱私規則使用聽寫。選擇和審查會開啟檔案清單。移除時請先選擇版本。"),
};

ProjectVoiceWords projectVoiceWords(String language) => projectVoiceLanguages[language] ?? projectVoiceLanguages['en']!;

String _normalized(String text) => text.toLowerCase()
    .replaceAll(RegExp(r'[\p{P}\p{S}]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ').trim();

// A question is not an instruction, even when punctuation is all that
// distinguishes it from a command. Do not erase this signal in normalization.
bool _isQuestion(String text) => RegExp(r'[?？؟]').hasMatch(text);

/// Closed vocabulary: no command embedded in another sentence is executed.
/// With [buttons], the names on the app's own buttons count as well.
ProjectVoiceAction? parseProjectVoice(String text, String language, {Map<String, ProjectVoiceAction> buttons = const {}}) {
  if (_isQuestion(text)) return null;
  final words = projectVoiceWords(language), said = _normalized(text);
  final at = words.phrases.indexWhere((p) => _normalized(p) == said);
  if (at >= 0) return ProjectVoiceAction.values[at];
  for (final MapEntry(key: name, value: action) in buttons.entries) {
    if (_normalized(name) == said) return action;
  }
  return null;
}

/// How many of 100 letters are the same.
int _alike(String a, String b) {
  final from = a.replaceAll(' ', '').runes.toList(), to = b.replaceAll(' ', '').runes.toList();
  if (from.isEmpty) return 0;
  var row = [for (var i = 0; i <= to.length; i++) i];
  for (var i = 1; i <= from.length; i++) {
    final next = [i];
    for (var j = 1; j <= to.length; j++) {
      next.add([row[j] + 1, next[j - 1] + 1, row[j - 1] + (from[i - 1] == to[j - 1] ? 0 : 1)].reduce(min));
    }
    row = next;
  }
  return max(0, (100 * (1 - row.last / from.length)).round());
}

/// A possible Bengali command, never an executable command or a replacement
/// transcript. The recognizer can mishear even a negation. An approximate
/// match must be consciously selected in the dialog before it can be used.
String? suggestProjectVoiceCommand(String heard, String language) {
  if (language != 'bn' || _isQuestion(heard) ||
      parseProjectVoice(heard, language) != null) return null;
  final said = _normalized(heard);
  if (said.isEmpty || said.runes.length > 160) return null;
  final tokens = said.split(' ');
  // Handle common explicit negations, including common joined forms. This is
  // not a complete grammar or a guarantee of recognizing every negation.
  if (tokens.any((w) => const {'না', 'নি', 'নয়', 'নয়', 'নেই', 'নাহয়'}.contains(w)) ||
      said.endsWith('না') || said.endsWith('নি')) return null;
  final found = [
    for (final p in projectVoiceWords(language).phrases)
      if (_normalized(p).split(' ').length == tokens.length) (_alike(_normalized(p), said), p),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  if (found.isEmpty || found.first.$1 < 75 ||
      (found.length > 1 && found.first.$1 - found[1].$1 < 15)) return null;
  return found.first.$2;
}

Future<ProjectVoiceAction?> showProjectVoiceDialog(BuildContext context, {
  Future<String?> Function()? listen, required Future<void> Function() stop,
}) => showDialog<ProjectVoiceAction>(
  context: context,
  builder: (_) => _ProjectVoiceDialog(listen: listen, stop: stop),
);

class _ProjectVoiceDialog extends StatefulWidget {
  const _ProjectVoiceDialog({required this.listen, required this.stop});
  final Future<String?> Function()? listen;
  final Future<void> Function() stop;
  @override
  State<_ProjectVoiceDialog> createState() => _ProjectVoiceDialogState();
}

class _ProjectVoiceDialogState extends State<_ProjectVoiceDialog> {
  final _text = TextEditingController();
  bool _listening = false, _failed = false;
  String? _suggestedPhrase;
  bool _suggestionSelected = false;

  void _clearSuggestion() {
    _suggestedPhrase = null;
    _suggestionSelected = false;
  }
  @override
  void dispose() {
    _stop();
    _text.dispose();
    super.dispose();
  }

  /// Stops the microphone at once, and what it still hears counts for nothing.
  void _stop() {
    if (!_listening) return;
    _listening = false;
    unawaited(widget.stop());
  }

  Future<void> _listen() async {
    if (_listening || widget.listen == null) return;
    setState(() {
      _listening = true;
      _failed = false;
      _clearSuggestion();
      _text.clear();
    });
    String? words;
    try { words = await widget.listen!(); } catch (_) { words = null; }
    if (!mounted || !_listening) return;
    setState(() {
      _listening = false;
      _failed = words == null || words.trim().isEmpty;
      if (!_failed) {
        // Preserve the recognizer's actual words. Only offer a separate
        // suggestion; the action remains disabled until it is selected.
        _text.text = words!;
        _suggestedPhrase = suggestProjectVoiceCommand(_text.text, languageOf(context));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context), language = languageOf(context);
    final words = projectVoiceWords(language);
    final actionText = _suggestionSelected && _suggestedPhrase != null
        ? _suggestedPhrase! : _text.text;
    final action = parseProjectVoice(actionText, language, buttons: {
      t.projectZip: ProjectVoiceAction.importZip,
      t.projectPick: ProjectVoiceAction.choose,
      t.projectSave: ProjectVoiceAction.saveAnswer,
    });
    return AlertDialog(
      scrollable: true,
      title: Text(words.title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(words.instructions),
        const SizedBox(height: 12),
        TextField(key: const Key('project-command-text'), controller: _text, enabled: !_listening,
          onChanged: (_) => setState(_clearSuggestion), decoration: InputDecoration(labelText: words.title)),
        if (language == 'bn' && !_listening && _suggestedPhrase != null) ...[
          const SizedBox(height: 8),
          const Text('আপনি কি এই কমান্ডটি বলতে চেয়েছেন?'),
          ChoiceChip(
            key: const Key('project-command-suggestion'),
            label: Text(_suggestedPhrase!),
            selected: _suggestionSelected,
            onSelected: (selected) => setState(() => _suggestionSelected = selected),
          ),
        ],
        if (widget.listen != null) IconButton(
          key: const Key('project-command-mic'), tooltip: t.listen,
          onPressed: _listening ? null : _listen, icon: const Icon(Icons.mic)),
        if (_listening) const LinearProgressIndicator(),
        if (_failed) Text(t.cannotListen),
        for (final phrase in words.phrases) TextButton(
          onPressed: _listening ? null : () => setState(() {
            _clearSuggestion();
            _text.text = phrase;
          }), child: Text(phrase)),
      ]),
      actions: [
        TextButton(
          onPressed: () {
            _stop();
            Navigator.pop(context);
          },
          child: Text(t.cancel)),
        FilledButton(key: const Key('project-command-run'),
          onPressed: _listening || action == null ? null : () => Navigator.pop(context, action),
          child: Text(action == null ? t.next : words.phrases[action.index])),
      ],
    );
  }
}
