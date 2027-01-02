import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'agreements.dart';
import 'api.dart';
import 'device.dart';
import 'help.dart';
import 'l10n/app_localizations.dart';
import 'languages.dart';
import 'opening.dart';
import 'panels.dart' show BillingButton, PlanFacts, hasWork, saveWork;
import 'screen.dart';
import 'session.dart' as s;
import 'setup.dart';
import 'speech.dart';
import 'tester.dart';
import 'ui.dart' show showPanel;
import 'voice.dart' show insideVoice;
import 'workspace.dart';

/// Inside the app the brand is black, so nobody takes it for one of the AIs. Indigo is only for the icon and the opening screen.
const _black = Color(0xFF141414);

ThemeData _theme(Brightness brightness, String font) {
  final light = brightness == Brightness.light;
  final scheme = ColorScheme.fromSeed(seedColor: _black, brightness: brightness, dynamicSchemeVariant: DynamicSchemeVariant.monochrome).copyWith(
    primary: light ? _black : const Color(0xFFF2F2F2),
    onPrimary: light ? Colors.white : _black,
    error: light ? const Color(0xFFB3261E) : const Color(0xFFF2B8B5),
    surface: light ? const Color(0xFFFFFCFA) : const Color(0xFF1F282D),
    onSurface: light ? const Color(0xFF202C35) : const Color(0xFFEEF3F3),
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: switch (font) { '' => 'Atkinson Hyperlegible Next', 'device' => null, _ => font },
    // The small print is a size larger than usual, so nobody has to squint.
    textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 15), bodySmall: TextStyle(fontSize: 14), labelSmall: TextStyle(fontSize: 13)),
    // A shade deeper than white, easier on the eyes.
    scaffoldBackgroundColor: light ? const Color(0xFFF3EDE8) : const Color(0xFF141A1D),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(48, 50))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(48, 50))),
  );
}

class CollabRaterApp extends StatefulWidget {
  const CollabRaterApp({super.key, required this.session, required this.workspace, required this.speech, this.opening = Duration.zero, this.lock});
  final s.Session session;
  final Workspace workspace;
  final Speech speech;

  /// How long the opening screen shows at least. Zero leaves it out.
  final Duration opening;

  /// Only in a copy for testers: keeps the app shut, after the opening screen, until this phone is approved.
  final TesterLock? lock;

  @override
  State<CollabRaterApp> createState() => _CollabRaterAppState();
}

class _CollabRaterAppState extends State<CollabRaterApp> {
  final _navigator = GlobalKey<NavigatorState>();
  s.Session get session => widget.session;
  late bool _opened = widget.opening == Duration.zero;

  /// Changes only when the setup opens or closes, so the whole app is not drawn again for every word of a chat.
  late final _setUp = ValueNotifier(_step);
  void _look() {
    final before = _setUp.value;
    _setUp.value = _step;
    if (before != _setUp.value || !_wasReady) _tell();
    _wasReady = widget.workspace.ready;
  }

  bool _wasReady = false;
  bool _telling = false;
  String get _who => session.account?.email ?? '';

  /// The server keeps who agreed to which terms. If it can't be reached now, the next start tries again.
  Future<void> _tell() async {
    final who = _who;
    if (_telling || session.step != s.Step.account || !widget.workspace.mustTell(agreementVersion, who)) return;
    _telling = true;
    try {
      if (await session.keepAgreement(agreementVersion) && mounted && widget.workspace.settings.agreedBy == who) widget.workspace.agreementKept();
    } finally {
      _telling = false;
    }
  }

  int get _step => widget.workspace.mustAgree(agreementVersion, _who) ? 2 : widget.workspace.mustSetUp ? 1 : 0;

  @override
  void initState() {
    super.initState();
    session.addListener(_leave);
    widget.workspace.addListener(_look);
    widget.lock?.addListener(_leave);
  }

  @override
  void dispose() {
    session.removeListener(_leave);
    widget.workspace.removeListener(_look);
    widget.lock?.removeListener(_leave);
    super.dispose();
  }

  bool get _locked => widget.lock != null && widget.lock!.step != TesterStep.open;

  /// A test copy has ended, and the person is signing in to save their work. Going back leads to the page that says it has ended.
  bool _toSave = false;
  void _signInToSave() {
    session.useExistingAccount();
    setState(() => _toSave = true);
  }

  Widget _lockPage() {
    final w = widget.workspace, ended = widget.lock!.byDay && widget.lock!.step == TesterStep.ended;
    return LockPage(widget.lock!,
        // Only for the person who is signed in. The work is theirs, and nothing of somebody else's shows while it is being opened.
        onSave: ended && session.step == s.Step.account && w.ready && hasWork(w) ? (context) => saveWork(context, w) : null,
        // Without a language the app was never used, so there is nothing to save.
        onSignIn: ended && session.step != s.Step.account && session.step != s.Step.blocked && !session.askLanguage ? _signInToSave : null);
  }

  /// Closes open windows when the user signs out, the account is blocked or a tester's time is up.
  void _leave() {
    if (session.step == s.Step.welcome || session.step == s.Step.account) _toSave = false;
    _look();
    _tell();
    if (session.step != s.Step.account || _locked) _navigator.currentState?.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session, widget.lock, _setUp]),
        builder: (context, _) => MaterialApp(
          navigatorKey: _navigator,
          title: 'CollabRater',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light, session.font),
          darkTheme: _theme(Brightness.dark, session.font),
          themeMode: session.theme,
          locale: session.locale,
          supportedLocales: appLocales,
          localizationsDelegates: languageDelegates,
          home: !_opened
              ? Opening(
                  least: widget.opening,
                  ready: () => session.step != s.Step.loading && widget.workspace.ready && widget.lock?.step != TesterStep.loading,
                  onDone: () => setState(() => _opened = true),
                )
              : _locked && !_toSave
              ? ListenableBuilder(listenable: widget.workspace, builder: (_, _) => _lockPage())
              : session.step == s.Step.account && widget.workspace.mustAgree(agreementVersion, _who)
              ? AgreementPage(w: widget.workspace, who: _who, logo: const _Logo(), onDecline: session.signOut)
              : session.step == s.Step.account && widget.workspace.mustSetUp
              ? SetupPage(session: session, w: widget.workspace, speech: widget.speech, logo: const _Logo())
              : session.step == s.Step.account
              ? MainScreen(
                  session: session,
                  workspace: widget.workspace,
                  speech: widget.speech,
                  logo: const _Logo(),
                  onAccount: () {
                    final context = _navigator.currentContext!;
                    showPanel(
                      context,
                      AppLocalizations.of(context).accountTitle,
                      (_) => ListenableBuilder(listenable: session, builder: (_, __) => _AccountPage(session, widget.workspace)),
                    );
                  },
                )
              : _Shell(session, keys: widget.workspace.needsKeys, lastDay: (widget.lock?.byDay ?? false) ? widget.lock!.lastDay : null),
        ),
      );
}

class _Shell extends StatelessWidget {
  const _Shell(this.session, {required this.keys, this.lastDay});

  /// Only in a test copy: the last day it works.
  final DateTime? lastDay;
  final bool keys;
  final s.Session session;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: const Row(mainAxisSize: MainAxisSize.min, children: [
          _Logo(),
          SizedBox(width: 12),
          Flexible(child: Text('CollabRater', overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold))),
        ]),
        actions: [
          PopupMenuButton<String>(
            tooltip: t.language,
            icon: const Icon(Icons.language),
            onSelected: (code) => session.setLanguage(code.isEmpty ? null : code),
            itemBuilder: (_) => [
              PopupMenuItem(value: '', child: Text(t.sameAsDevice)),
              for (final l in appLanguages.entries) PopupMenuItem(value: l.key, child: Text(l.value)),
            ],
          ),
          IconButton(
            tooltip: t.lightDark,
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => session.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
          ),
          IconButton(tooltip: t.help, icon: const Icon(Icons.help_outline), onPressed: () => showHelp(context)),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Card(
                    color: colors.surface,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: session.askLanguage && session.step != s.Step.loading
                          ? _LanguagePage(session)
                          : KeyedSubtree(key: ValueKey(session.step), child: _screen(context, t)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _screen(BuildContext context, AppLocalizations t) => switch (session.step) {
        s.Step.loading => _Page(t.loading, session: session, children: const [LinearProgressIndicator()]),
        s.Step.unreachable =>
          _Page('CollabRater', session: session, children: [_main(t.tryAgain, session.begin)]),
        s.Step.closed => _Page(t.closedTitle, session: session, showError: false),
        s.Step.welcome => _StartPage(session, keys: keys, lastDay: lastDay),
        s.Step.notice => _Page(t.noticeTitle, session: session, children: [
            _Quote(t.safetyNotice),
            Text(t.providerNotice),
            _main(t.agree, () => session.acceptNotice(languageOf(context))),
            _other(t.back, session.back),
          ]),
        s.Step.email => _EmailPage(session),
        s.Step.code => _CodePage(session),
        s.Step.waiting => _Page(t.waitingTitle, body: t.waitingBody, session: session, children: [_other(t.back, session.back), if (session.canLeave) _LeaveButton(session)]),
        s.Step.review => _Page(t.reviewTitle, body: t.reviewBody, session: session, children: [_other(t.back, session.back), if (session.canLeave) _LeaveButton(session)]),
        s.Step.blocked => _Page(t.blockedTitle, body: session.blockedByPerson ? t.errNeedsPerson : session.emailConfirmed ? t.unblockNext : t.blockedBody,
            session: session,
            children: [_main(session.blockedByPerson ? t.tryAgain : t.unblock, session.unblock)]),
        s.Step.account => const SizedBox.shrink(),
        s.Step.deleted => _Page(t.deletedTitle,
            body: session.storeStillCharging ? t.deletedStore : null,
            session: session,
            children: [_other(t.next, session.back)]),
      };

  Widget _main(String label, VoidCallback action) =>
      FilledButton(onPressed: session.busy ? null : action, child: Text(label, textAlign: TextAlign.center));
  Widget _other(String label, VoidCallback action) =>
      OutlinedButton(onPressed: session.busy ? null : action, child: Text(label, textAlign: TextAlign.center));
}

String _words(AppLocalizations t, ApiError e) => switch (e.name) {
      'adults_only' => t.errAdults,
      'bad_birth' => t.errBirth,
      'bad_email' => t.errEmail,
      'bad_code' => t.errCode,
      'slow_down' => t.errWait('${(e.retryAfter / 60).ceil()}'),
      'emails_used_up' => t.errEmailsUsed,
      'offline' => t.errOffline,
      'payment_not_connected' => t.storeNotConnected,
      'needs_person' => t.errNeedsPerson,
      'email_failed' => t.errEmailFailed,
      _ => t.errOther,
    };

/// A title, an optional sentence, any problem, then the rest of the screen.
/// The very first page. The language is the device's own, or English where the app does not have that one, and the user can pick another
/// before any voice is downloaded. How large a voice is, is said first.
class _LanguagePage extends StatelessWidget {
  const _LanguagePage(this.session);
  final s.Session session;

  void _on(String language) {
    unawaited(insideVoice.get(language));
    session.languageChosen();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final code = languageOf(context), language = Localizations.localeOf(context).languageCode;
    return FutureBuilder(
      key: ValueKey(code),
      future: insideVoice.toFetch(language),
      builder: (context, size) {
        final mb = size.data ?? 0;
        return _Page(t.language, session: session, showError: false, children: [
          DropdownButtonFormField<String>(
            key: const Key('firstLanguage'),
            isExpanded: true,
            initialValue: code,
            items: [for (final l in appLanguages.entries) DropdownMenuItem(value: l.key, child: Text(l.value))],
            onChanged: (v) => session.setLanguage(v),
          ),
          if (mb > 0) ...[
            Text(t.askVoice(appLanguages[code]!, '$mb')),
            FilledButton(key: const Key('firstDownload'), onPressed: () => _on(language), child: Text(t.download)),
            OutlinedButton(key: const Key('firstNext'), onPressed: session.languageChosen, child: Text(t.next)),
          ] else
            // At the very first start the voice is still being put in place, which takes seconds on a slow phone. Nobody waits for that here:
            // Next goes on at once. It never downloads anything, also not when the size could not be found out. Only Download does that,
            // and if a voice has to come, the app asks when it is needed.
            FilledButton(key: const Key('firstNext'), onPressed: session.languageChosen, child: Text(t.next)),
        ]);
      },
    );
  }
}

class _Page extends StatelessWidget {
  const _Page(this.title, {required this.session, this.body, this.children = const [], this.showError = true});
  final String title;
  final String? body;
  final s.Session session;
  final List<Widget> children;
  final bool showError;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final error = session.error;
    final parts = <Widget>[
      Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      ),
      if (body != null) Text(body!),
      if (error != null && showError)
        Semantics(liveRegion: true, child: _Quote(_words(t, error), icon: Icons.info_outline)),
      ...children,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, part) in parts.indexed) ...[if (i > 0) const SizedBox(height: 14), part],
      ],
    );
  }
}

/// The start for a new person: email and age on one page. Whoever has an account goes on from here too.
class _StartPage extends StatefulWidget {
  const _StartPage(this.session, {required this.keys, this.lastDay});
  final DateTime? lastDay;
  final s.Session session;
  final bool keys;
  @override
  State<_StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<_StartPage> {
  late final _email = TextEditingController(text: widget.session.email);
  final _year = TextEditingController();
  int? _month;
  bool _adult = false;

  @override
  void dispose() {
    _email.dispose();
    _year.dispose();
    super.dispose();
  }

  void _submit() => widget.session.createAccount(Birth(int.tryParse(_year.text) ?? 0, _month ?? 0), _email.text);

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final months = DateFormat.MMMM(dateLanguage(context));
    return _Page(t.welcomeTitle, body: t.welcomeBody, session: widget.session, children: [
      if (widget.lastDay case final day?)
        _Quote(t.testNote(DateFormat.yMMMMd(dateLanguage(context)).format(day)), key: const Key('testNote'), icon: Icons.event),
      OutlinedButton(
        key: const Key('haveAccount'),
        onPressed: widget.session.busy ? null : widget.session.useExistingAccount,
        child: Text(t.haveAccount, textAlign: TextAlign.center),
      ),
      const Divider(),
      TextField(
        key: const Key('email'),
        controller: _email,
        decoration: InputDecoration(labelText: t.email, helperText: t.emailBody, helperMaxLines: 3),
        keyboardType: TextInputType.emailAddress,
        textDirection: TextDirection.ltr,
        textInputAction: TextInputAction.next,
        autocorrect: false,
      ),
      Text(t.ageTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
      Text(t.ageBody),
      DropdownButtonFormField<int>(
        key: const Key('month'),
        isExpanded: true,
        decoration: InputDecoration(labelText: t.month),
        items: [
          for (var m = 1; m <= 12; m++) DropdownMenuItem(value: m, child: Text(months.format(DateTime(2000, m)))),
        ],
        onChanged: (m) => _month = m,
      ),
      TextField(
        key: const Key('year'),
        controller: _year,
        decoration: InputDecoration(labelText: t.year, counterText: ''),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 4,
        onSubmitted: (_) => _adult ? _submit() : null,
      ),
      CheckboxListTile(
        key: const Key('adult'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _adult,
        onChanged: (v) => setState(() => _adult = v!),
        title: Text(t.adultBox),
      ),
      if (widget.keys) _Quote(t.keyNeeded, icon: Icons.key),
      FilledButton(key: const Key('create'), onPressed: widget.session.busy || !_adult ? null : _submit, child: Text(t.create)),
    ]);
  }
}

class _EmailPage extends StatefulWidget {
  const _EmailPage(this.session);
  final s.Session session;
  @override
  State<_EmailPage> createState() => _EmailPageState();
}

class _EmailPageState extends State<_EmailPage> {
  late final _email = TextEditingController(text: widget.session.email);

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _submit() => widget.session.sendCode(_email.text, languageOf(context));

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return _Page(t.emailTitle, body: t.emailBody, session: widget.session, children: [
      TextField(
        key: const Key('email'),
        controller: _email,
        autofocus: true,
        decoration: InputDecoration(labelText: t.email),
        keyboardType: TextInputType.emailAddress,
        textDirection: TextDirection.ltr,
        autocorrect: false,
        onSubmitted: (_) => _submit(),
      ),
      FilledButton(onPressed: widget.session.busy ? null : _submit, child: Text(t.sendCode)),
      OutlinedButton(onPressed: widget.session.back, child: Text(t.back)),
    ]);
  }
}

class _CodePage extends StatefulWidget {
  const _CodePage(this.session);
  final s.Session session;
  @override
  State<_CodePage> createState() => _CodePageState();
}

class _CodePageState extends State<_CodePage> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() => widget.session.submitCode(_code.text, deviceName);

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final practice = widget.session.practice ? widget.session.api.practiceCode : null;
    return _Page(t.codeTitle, body: t.codeBody(widget.session.email), session: widget.session, children: [
      if (practice != null) _Quote(t.practiceCode(practice), icon: Icons.science_outlined),
      TextField(
        key: const Key('code'),
        controller: _code,
        autofocus: true,
        decoration: InputDecoration(labelText: t.code, counterText: ''),
        style: const TextStyle(fontSize: 24, letterSpacing: 6),
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        maxLength: 7,
        onSubmitted: (_) => _submit(),
      ),
      FilledButton(onPressed: widget.session.busy ? null : _submit, child: Text(t.signIn)),
      OutlinedButton(onPressed: widget.session.changeEmail, child: Text(t.otherEmail, textAlign: TextAlign.center)),
    ]);
  }
}

/// Deletes a sign-up that is still waiting, after one question.
class _LeaveButton extends StatelessWidget {
  const _LeaveButton(this.session);
  final s.Session session;
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return TextButton(
      key: const Key('leave'),
      style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
      onPressed: session.busy
          ? null
          : () async {
              final sure = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(content: Text(t.deleteQuestion), actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.cancel)),
                  TextButton(key: const Key('confirmLeave'), onPressed: () => Navigator.pop(context, true), child: Text(t.deleteAccount)),
                ]),
              );
              if (sure ?? false) await session.leave();
            },
      child: Text(t.deleteAccount),
    );
  }
}

class _AccountPage extends StatelessWidget {
  const _AccountPage(this.session, this.workspace);
  final s.Session session;
  final Workspace workspace;

  Future<void> _confirmDelete(BuildContext context) async {
    final t = AppLocalizations.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(t.deleteQuestion),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t.cancel)),
          TextButton(key: const Key('confirmDelete'), onPressed: () => Navigator.pop(context, true), child: Text(t.deleteAccount)),
        ],
      ),
    );
    if (sure ?? false) {
      await session.deleteAccount();
      if (session.step == s.Step.deleted) await workspace.eraseEverything();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final account = session.account;
    if (account == null) return const SizedBox.shrink();
    final off = session.busy;
    return _Page(t.accountTitle, body: t.signedInAs(account.email), session: session, children: [
      Text(account.paid || workspace.paid ? t.planPaid : t.planFree),
      PlanFacts(workspace),
      BillingButton(workspace),
      Text(t.whyEmail, key: const Key('whyEmail')),
      Text(t.providerNotice),
      const Divider(),
      Text(t.devices, style: Theme.of(context).textTheme.titleMedium),
      for (final d in session.devices)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.devices),
          title: Text(d.name),
          subtitle: d.thisDevice ? Text(t.thisDevice) : null,
        ),
      OutlinedButton(onPressed: off ? null : session.signOut, child: Text(t.signOut)),
      OutlinedButton(onPressed: off ? null : () => session.signOut(everywhere: true), child: Text(t.signOutAll)),
      TextButton(
        onPressed: off ? null : () => _confirmDelete(context),
        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
        child: Text(t.deleteAccount),
      ),
    ]);
  }
}

class _Quote extends StatelessWidget {
  const _Quote(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (icon != null) ...[Icon(icon), const SizedBox(width: 10)],
          Expanded(child: SelectableText(text)),
        ]),
      );
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final height in const [15.0, 22.0, 15.0])
              Container(
                width: 5,
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.onPrimary, borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        ),
      );
}

/// On a device whose memory or processor can't take three AIs. Carl, Dec 31, 2026: then the software can't be loaded.
class TooSmallApp extends StatelessWidget {
  const TooSmallApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'CollabRater',
        debugShowCheckedModeBanner: false,
        supportedLocales: appLocales,
        localizationsDelegates: languageDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFFF1F0F8),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset('assets/opening.png', height: 150, semanticLabel: 'CollabRater'),
                    const SizedBox(height: 16),
                    Text(AppLocalizations.of(context).tooSmall, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, color: Colors.black)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}
