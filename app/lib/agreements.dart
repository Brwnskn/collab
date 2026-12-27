import 'package:flutter/material.dart';

import 'ui.dart';
import 'workspace.dart';

/// Changes whenever the words below change. Everyone is then asked once more.
const agreementVersion = 'draft-2026-12-27';

/// The terms, from Carl's drafts. Each part is a heading and its words.
const termsOfUse = [
  ('What CollabRater is', 'CollabRater, operated by B², is a place where AIs from different companies work as one team, with you in charge. CollabRater is not an AI, and B² is not an AI company. It does not own, operate or control the AIs, internet services, cloud storage companies or other outside services you can reach through it.'),
  ('Who can use it', 'You must be 18 or older. Keep your sign-in email safe. One account is for one person.'),
  ('What is not allowed', 'You may not use CollabRater to threaten anyone, or to plan or cause harm. You may not use it for sexual content involving anyone under 18, for fraud, for breaking into anything, or to interfere with the service. Dark or violent fiction is allowed, but not real instructions for hurting people. We may block an account that breaks these rules or seems to belong to someone under 18. The app shows how to ask for a review.'),
  ('Plans and price', 'The free plan shows ads and gives 10 hours of active time a week. Unused time does not carry over, and the hours start again on Monday. The paid plan has no ads and no weekly time limit. The full price shows before you pay. It renews every month until you cancel.'),
  ('Your own keys and what the AIs cost', 'Keys come from the AI companies, not from us. Your key is an agreement between you and that company. You choose the AI companies and you pay them directly, under their prices and rules. CollabRater does not sell AI, does not set those prices, and does not track or pay those charges. Prices can change at any time.'),
  ('Teams of bots', 'Bots run only on your own key, your own plan credits or your own computer. More bots mean more use. Set a spending limit with each AI company before you start a team.'),
  ('Limits set by the AI companies', 'Each AI company decides how much you can use its AI, what it will answer and when it is available. Even if you have an unlimited plan with a company, it can limit, delay or block messages. We cannot raise or remove those limits.'),
  ('Affiliate links', 'B² may receive a commission from some outside companies. That does not mean B² owns or controls them. Such a link says “We earn money if you buy” beside it. You buy from that company, not from us.'),
  ('AI answers', 'The answers are written by AI, and they can be incomplete, wrong, out of date or misleading. The Watchdog and the filter do not guarantee that something is right. Check anything important. For health, legal or money questions, ask a qualified person.'),
  ('Your data and backups', 'Your chats and files are kept on your device. You are responsible for your device, your backups and your backup password. We cannot bring back something that was only on a lost or broken device.'),
  ('Outside services', 'As far as the law allows, B² is not responsible for losses that come from outside services it does not control. This includes cloud storage failures, internet failures, wrong AI answers, billing disputes, price changes, account suspensions and services that end. Take a dispute about an outside service to that company.'),
  ('No promises', 'As far as the law allows, CollabRater comes “as is” and “as available”, without promises about how suitable it is for a purpose or that every outside service will stay available.'),
  ('Limits of our responsibility', 'As far as the law allows, B² is not responsible for indirect losses, such as lost profit, lost business, lost data or lost time. Nothing here takes away rights or responsibilities that the law does not allow to be taken away, wherever you live.'),
  ('If one part does not hold', 'If one part of these terms turns out not to be valid, the rest still applies.'),
];

const privacyPolicy = [
  ('No one under 18', 'CollabRater is for adults only. We ask for your birth month and year when you sign up, and we do not keep them.'),
  ('What stays on your device', 'Your chats, private conversations, bots, documents, projects and AI keys are stored on your own device, locked. B² does not keep a permanent copy of ordinary conversations or files. If you make a backup, you choose where to keep it.'),
  ('What we keep', 'We may keep what is needed to run the service: your email address, language, sign-up date, that you are an adult, the names of your signed-in devices, how much of the free plan you used as numbers only, your plan and its payment reference, and which version of these terms you agreed to and when. We never see or store your card number.'),
  ('What happens to your messages', 'With your own keys, your messages go straight from your device to those AI companies. One of them does the safety check. A private conversation goes only to that one AI. If a built-in free AI is in the chat, the message passes through our service and is not stored.'),
  ('The AI companies', 'Every AI company you use receives what you send to its AI and follows its own privacy policy. Some use messages on free keys to improve their products. Do not send anything you want to keep secret.'),
  ('Safety', 'Messages are checked for threats, harm to children, danger to life and signs that the user is under 18. When there is a serious danger, a record of the kind of danger may be kept, and the authorities may be told where the law requires or allows it.'),
  ('Voice', 'If you speak instead of typing, your device turns your voice into text. It may use Google, Microsoft or the device’s maker to do that. We never record your voice.'),
  ('Cloud storage', 'If you save a backup to a cloud service, that company runs the storage under its own terms and prices. The file is locked with your password before it leaves the app.'),
  ('Your choices', 'You can ask to see, correct, move or delete the data we have about you. You can delete your account yourself under Your account.'),
];

Widget _words(BuildContext context, List<(String, String)> parts) => Gap([
      for (final (title, words) in parts) ...[heading(context, title), SelectableText(words)],
    ]);

Future<void> showTerms(BuildContext context) => showPanel(context, T.of(context).terms, (context) => _words(context, termsOfUse));
Future<void> showPrivacy(BuildContext context) => showPanel(context, T.of(context).privacyPolicy, (context) => _words(context, privacyPolicy));

/// Shown before the app can be used, and again when the terms change. Nothing is ticked in advance.
class AgreementPage extends StatefulWidget {
  const AgreementPage({super.key, required this.w, required this.logo, required this.onDecline});
  final Workspace w;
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
                OutlinedButton(key: const Key('readTerms'), onPressed: () => showTerms(context), child: Text(t.terms)),
                OutlinedButton(key: const Key('readPrivacy'), onPressed: () => showPrivacy(context), child: Text(t.privacyPolicy)),
                CheckboxListTile(
                  key: const Key('agreeBox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _yes,
                  onChanged: (v) => setState(() => _yes = v!),
                  title: Text(t.agreeWords),
                ),
                FilledButton(key: const Key('agreeTerms'), onPressed: _yes ? () => widget.w.agree(agreementVersion) : null, child: Text(t.agreeButton)),
                TextButton(key: const Key('declineTerms'), onPressed: widget.onDecline, child: Text(t.declineButton)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
