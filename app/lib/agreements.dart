import 'package:flutter/material.dart';

import 'languages.dart';
import 'legal_acknowledgements.dart';
import 'terms_words.dart';
import 'ui.dart';
import 'workspace.dart';

/// Changes whenever the words below change. Everyone is then asked once more.
const agreementVersion = 'draft-2027-01-02b';
const legalUpdateDate = '2027-01-02';

(String, String) _legalText(BuildContext context) =>
    legalAcknowledgements[languageOf(context)] ?? legalAcknowledgements['en']!;
String _updated(BuildContext context) => '${_legalText(context).$2}: $legalUpdateDate';

/// The terms and the privacy statement in the app's language, or in English.
(List<(String, String)>, List<(String, String)>) _own(BuildContext context) =>
    termsWords[languageOf(context)] ?? termsWords['en']!;

Widget _words(BuildContext context, List<(String, String)> parts) => Gap([
      Text(_updated(context)),
      for (final (title, words) in parts) ...[heading(context, title), SelectableText(words)],
    ]);

Future<void> showTerms(BuildContext context) => showPanel(context, T.of(context).terms, (context) => _words(context, _own(context).$1));
Future<void> showPrivacy(BuildContext context) => showPanel(context, T.of(context).privacyPolicy, (context) => _words(context, _own(context).$2));

/// Shown before the app can be used, and again when the terms change. Nothing is ticked in advance.
class AgreementPage extends StatefulWidget {
  const AgreementPage({super.key, required this.w, required this.who, required this.logo, required this.onDecline});
  final Workspace w;

  /// The email of the account that agrees.
  final String who;
  final Widget logo;
  final VoidCallback onDecline;
  @override
  State<AgreementPage> createState() => _AgreementPageState();
}

class _AgreementPageState extends State<AgreementPage> {
  bool _yes = false;
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Gap([
                Row(children: [widget.logo, const SizedBox(width: 12), const Flexible(child: Text('CollabRater', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)))]),
                Semantics(header: true, child: Text(t.agreeTitle, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold))),
                Text(t.agreeBody),
                // Carl, Jan 1, 2027: said at the beginning and again at the end, so nobody can miss it.
                Note('${t.payKeys}\n\n${t.payCloud}', icon: Icons.info_outline),
                Text(t.noCookies),
                Text(t.whyEmail),
                OutlinedButton(key: const Key('readTerms'), onPressed: () => showTerms(context), child: Text(t.terms)),
                OutlinedButton(key: const Key('readPrivacy'), onPressed: () => showPrivacy(context), child: Text(t.privacyPolicy)),
                OutlinedButton(key: const Key('readLegalNotice'), onPressed: () => showLegalNotice(context), child: Text(t.legalNotice)),
                CheckboxListTile(
                  key: const Key('agreeBox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _yes,
                  onChanged: (v) => setState(() => _yes = v!),
                  title: Text(_legalText(context).$1),
                ),
                Text('${t.payKeys} ${t.payCloud}', style: const TextStyle(fontWeight: FontWeight.bold)),
                FilledButton(key: const Key('agreeTerms'), onPressed: _yes ? () => widget.w.agree(agreementVersion, widget.who) : null, child: Text(t.agreeButton)),
                TextButton(key: const Key('declineTerms'), onPressed: widget.onDecline, child: Text(t.declineButton)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where B² can be reached by post. Carl gave it on Dec 27, 2026.
const businessAddress = 'C.V. Boyd\n2840 South Church Street, Apt H806\nMurfreesboro, TN 37128\nUSA';

/// Who runs the app, as German law asks.
Future<void> showLegalNotice(BuildContext context) => showPanel(
      context,
      T.of(context).legalNotice,
      (context) => Gap([
        Text(_updated(context)),
        const Text('CollabRater Team™', style: TextStyle(fontWeight: FontWeight.bold)),
        Text(T.of(context).legalOperator),
        const Text(businessAddress),
      ]),
    );
