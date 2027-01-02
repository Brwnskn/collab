# Decisions
## Made by Carl
| No. | Date | Decision |
| --- | --- | --- |
| D01 | Dec 27, 2026 | The approved home screen is locked. Nothing is added to it. |
| D02 | Dec 27, 2026 | Not wanted: answer again, thumbs up and down, chat archive, search inside a chat. |
| D03 | Dec 27, 2026 | The plus button holds everything a standard AI chat has. |
| D04 | Dec 27, 2026 | B² stores no user files. Downloads go into folders on the user's own device. |
| D05 | Dec 27, 2026 | Later, not now: live captions, video calls inside the app, showing the table on a TV. |
| D06 | Dec 27, 2026 | All 33 languages have equal priority and the same acceptance rules. No commercial release until all are 100% verified. Only Carl can make an exception. |
| D07 | Dec 27, 2026 | Free: 10 hours a week, 20 messages a day. Paid: $2.50 a month. |
| D08 | Dec 27, 2026 | No card at sign-up. This replaces his earlier rule that everyone registers with a card. |
| D09 | Dec 27, 2026 | The app always asks before it replaces an AI. |
| D10 | Dec 27, 2026 | The Legal notice shows the address Carl gave. He was told everyone can read it and kept it. |

## Waiting for Carl
| No. | Question |
| --- | --- |
| Q03 | Answered Dec 28, 2026: Carl made the repository public, so GitHub's tests are free. |

## More from Carl, Dec 28, 2026
| No. | Decision |
| --- | --- |
| D11 | GitHub builds only when Carl says so. One Android build next. |
| D12 | The app says plainly that not all AIs are the same, and shows each one's strengths with an example. |
| D13 | Colors at the table must always be easy to tell apart. Two alike: the app makes one lighter and one darker. Three or more: the app asks the user to change one. All of it ends with the session, and each AI gets its own color back by itself. |
| D14 | The AI list goes by region, in color blocks from yellow to blue, with company, link and paid or free, and says that CollabRater is not an AI company and does not pay for AI services. Carl sees the names before the list goes into the app. |
| D15 | Android 9 and newer instead of Android 7. |
| D16 | iPhones from 2018 (XS, XR) and newer. The setting stays at iOS 15, which covers them. |
| D17 | Accounts not used for 6 months are deleted by themselves, after an email at least 14 days before. Never while a subscription is open. Blocked accounts and accounts with an open alert or report stay. |
| D18 | Linux: Ubuntu 22.04 and newer. |
| D19 | Amazon Fire tablets, from Fire OS 7 (built on Android 9). Same app, through Amazon's own store and payments. Later. |
| D20 | A chat can be copied three ways: text with sources, pictures only, or everything as one file. The app says first how much space it takes up. |
| D21 | The picture library is called Gallery. It is under More in the menu, and pictures can be copied from it. |

- **Dec 28, 2026, Carl:** We respect the privacy of our users and do not store their chats or backups. The app says so in Settings and every time someone makes a backup, in all 33 languages. Not built: CollabRater's own voice ("the voice of the table is the user") and showing chats inside the AI companies' own apps.
- **Dec 28, 2026, Carl:** The app backs up by itself at the end of every conversation, when there is room. One locked file in Downloads/CollabRater/Backups, replaced each time; it starts once the user has chosen a backup password. Android 10 or newer and computers; not Android 9.
- **Dec 28, 2026, Carl:** The app reminds people about backups daily (not every 7 days), only when something is new. Once automatic backups are on, the reminder is about a copy in the user's own cloud storage, because the automatic one is lost with the device.
- **Dec 28, 2026, Carl:** ChatGPT audits line by line and gives files, lines and corrections. Claude makes the fixes and does all GitHub and Flutter testing. ChatGPT confirms. One shared failure list. Nothing is marked fixed without proof.
- **Dec 28, 2026, Carl:** No app is built until everything is complete and he says go. Tests are allowed.
- **Dec 28, 2026, Carl:** Everything is in all 33 languages, the website and the devices' own questions too.
- **Dec 29, 2026, Carl:** No practice answers, ever. A finished app can't give any (app/lib/main.dart). Accounts, emails and payment must become real too.
- **Dec 29, 2026, Carl:** Nothing is called done without a picture of the real app next to the approved design, and until he has seen it himself.
- **Dec 29, 2026, Carl:** The app listens by itself, without Google's window, and Talk has its own button. This replaces his decision of Dec 28 that CollabRater needs no voice of its own.
- **Dec 29, 2026, Carl:** The AIs wait in a field the user pulls out, and join when their key is loaded. Any AI can be added without a new build.
- **Dec 29, 2026, Carl:** Only parts with a license like Apache or MIT, so his own code stays his. The engine is Apache 2.0 and the ear is MIT. The voice has its own license, Open RAIL-M: it may be sold, with limits on misuse.
- **Dec 29, 2026, Carl sent a plan for video calls inside the app** (WebRTC, ICE with STUN/TURN, WebSocket, DTLS-SRTP and SFrame, H.264/VP9 and Opus). Video calls stay on the list for later, as he decided on Dec 27, until he says otherwise. (First written here: the relay would be a running cost. Corrected: Cloudflare lists 1,000 GB a month free, then $0.05 per GB.)
- **Dec 29, 2026, 11:34, Carl by voice: "Buy the empty pieces."** Read as "build the empty pieces" of the call code he sent. This moves the engine of video calls from later to now. Nothing was bought. It sits in `calls/`, apart from the app, with no button yet.
- **Dec 29, 2026, Carl by voice:** No lead AI, all are equal. The user is the one who brings the answers together and questions them. AIs show their sources. The tester code comes off: download and go. Free until he starts selling; then a message says $2.50 a month starts. His browser project is called Berater.
- **Dec 31, 2026, Carl by voice:** In a talk with the user's own key, the first AI gets the words while the safety check still runs, and only the first. Sending them to every AI at once would use up the limits. Help has to say so, with the reason.
- **Dec 31, 2026, Carl by voice:** "63 is enough." The list of AIs stays at 63. Lines 22 (100 or more AIs), 54 (more regions) and 65 (a free AI from every region) come off the list. Users can still add an AI that is not on it.
- **Dec 31, 2026, Carl by voice:** "Email reading, not just Gmail." Line 70 means any email. Linux comes last. Windows and Apple devices may keep their own listener.
- **Dec 31, 2026, Carl by voice:** CollabRater blocks the way to porn sites: no link to one opens from the app. What adults write or make themselves, or bring from their own device, is not censored. No porn in advertising. Anything sexual with a minor stays blocked, always. Still open: whether explicit pictures drawn by an AI are hidden, which Google Play asks for. To be built with the first of the seven, after ChatGPT's check. Not in the code yet.
- **Dec 31, 2026, Carl by voice:** No new blocks on what adults make, explicit pictures drawn by an AI included. He was told that Google Play can take the app down for those. The checks that are in the code stay as they are, and sexual content with a minor stays blocked. When CollabRater learns of sexual material with a minor, it is reported to the CyberTipline. Found while checking: with the user's own keys, B² learns nothing when the app blocks such a message, because no notice goes to the server. Not built.
- **Dec 31, 2026, Carl by voice:** In print: when we learn of sexual material with anyone under 18, we report it. No other safety checks are added; he does not want to be asked again. The privacy statement does not say that nobody reads along, because the AIs at the table do read the messages.
- **Dec 31, 2026, Carl by voice:** The app saves by itself. The app packs what it saves smaller by itself, because nothing in it changes. The user decides whether a backup has a password. This is number 8 of the things to build, and it does not go into the code before it is finished.
- **Dec 31, 2026, found by ChatGPT:** A backup without a password must not reach a cloud, because the privacy statement promises a lock. So Back up to my cloud always asks for a password. For backups on the device the user still decides, as Carl said.
- **Dec 31, 2026, chosen by Claude, for Carl to confirm:** Video calls for more than 4 people stop at 8 and stay free, straight from device to device. The other way, a company's video server, holds more people and costs money above its free amount.
- **Dec 31, 2026, Carl:** Saving, the shorter sign-up and email go into the real code once ChatGPT passes them. ChatGPT passed draft 3beeb58 the same day. No build was started.
- **Dec 31, 2026, Carl by voice:** The paid plan costs $5 a month (D07 said $2.50).
- **Dec 31, 2026, Carl by voice:** The free plan has the whole table too. The device decides how many AIs fit: four at most on Android phones and tablets, and by memory and processor on computers and Chromebooks. A device that can't seat three can't run the app. Free is 10 hours a week, and the $5 is for the use of the table beyond that. This ends the free plan's limit of 3 AIs (noted Dec 27).
- **Dec 31, 2026, Carl by voice:** The free plan keeps both limits, 10 hours a week and the messages, whichever comes first. Nothing about them was changed (D07: 20 messages a day).
- **Dec 31, 2026, Carl by voice:** Bielik is out. Its company's answer was never understood.
- **Dec 31, 2026, Carl by voice:** The table is not free. People get 10 hours a week or 20 messages a day to try it, and after that it costs $5 a month.
- **Jan 1, 2027, Carl by voice:** Nobody sits at the table without a key of their own, so B² never pays for an answer. The finished app can't be built any other way (`kRequiresAiKeys`).
- **Jan 1, 2027, Carl by voice:** Free time starts when the first key is in. Getting a key and putting it in never uses it up. Nothing announces when it starts. The box still shows what is left.
- **Jan 1, 2027, Carl by voice:** Every AI is a link to its company, at the table and in every list, and each key page links to the company's own guide where there is one.
- **Jan 1, 2027, Carl by voice:** CollabRater is sold in the stores only: Google Play, the App Store, the Microsoft Store and the Amazon Appstore. Linux is sold on B²'s own site. The website sends people to the store of their device.
- **Jan 1, 2027, Carl by voice:** Kindle (Amazon Fire) tablets are in now. D19 said later.
- **Jan 1, 2027, Carl by voice:** The voices are add-ons, the same way for Microsoft, Apple, Amazon and Linux.
- **Jan 1, 2027, Carl by voice:** The keys are called pass keys. One page tells all about them, on the website and in the Help. The start and Settings have a short paragraph that breaks off, with a blue More right behind it. The pictures for the Help are put to the side until Carl says so.
- **Jan 1, 2027, Carl by voice:** One link for each AI, the same in every list. With a pass key it goes straight to the table. Without one it leads to the page Pass keys, whichever link it was. The Add buttons lead there too. The page is under Settings and has a link for every AI.
- **Jan 1, 2027, Carl by voice:** Replace opens the same page. Tap an AI with a key and it is at the table in the old one's place. Without a key its key page comes first. The app always asks "are you sure" first. Claude had taken that question out without being asked to, and Carl had it put back.
- **Jan 1, 2027, Carl by voice:** The Gallery has a message on top: it holds a lot, it fills up quickly, many pictures slow the device down, and it is best to store them on a separate device.
- **Jan 1, 2027, Carl by voice:** Photos are kept apart from files, and both apart from the chats. There is no Library. The Gallery keeps the pictures, the documents and the files by itself. Forms come down as PDF. Replace stays at the table and does not go in the menu.
- **Jan 1, 2027, Carl by voice:** The name is Library and no longer Gallery. It stands in the menu itself, and so do the Scheduled items. It has filters and is sorted by year, month and day. It says to store it on a separate disk and to keep a backup on two devices.
- **Jan 1, 2027, Carl by voice:** Scheduling works while nobody is there, as far as the device allows it. The Help explains what scheduling is, that some apps go on in the background and some stop, and where to check it. It is used in the advertising.
- **Jan 1, 2027, Carl by voice:** Google Drive, OneDrive, Dropbox and iCloud are listed with their links. CollabRater does not pay for cloud storage and does not pay for pass keys. Both are said at the beginning and at the end, and on the agreement page. There are no cookies. Chats, photos and files are not saved by B². The account keeps what it needs, and the payment company keeps the card.
- **Jan 1, 2027, Carl by voice:** Removing things, picking several, the room used, the short list of chats and sections are done together. Archive stays out. Explore stays out until there are add-ons to show. There is no Create button: New project is inside Projects, and New chat is at the top.
- **Jan 1, 2027, Carl by voice:** The app says that the email address is kept on file, and why. Payment goes through the app store, so B² has no card details. Each project has a line of its own in the menu.
- **Jan 1, 2027:** Carl had the code checked by ChatGPT. All eight findings were right and are corrected (F169 to F176). Each one has a test. Nothing was sent to GitHub.
- **Jan 1, 2027:** ChatGPT checked the corrections. All ten new findings were right and are corrected (F177 to F185), each with a test. Nothing was sent to GitHub.
- **Jan 1, 2027:** Third check by ChatGPT. Five findings, all right, corrected as F186 to F190, each with a test. Nothing was sent to GitHub.
- **Jan 1, 2027, 12:07, Carl:** "start the git hub test". One run of App checks and Call checks. No build and no distribution.
- **Jan 1, 2027:** Carl sent ChatGPT's own correction CollabRater-F189.patch. It is in, without a change (F193).
- **Jan 1, 2027, Carl:** The Help function goes in now, in all 33 languages: CollabRater teaches the table and its functions aloud from the first start, and an AI at the table explains them when the user asks.
- **Jan 1, 2027, chosen by Claude, for Carl to confirm:** The lesson starts with a tap and not by itself, so a phone does not suddenly speak in public.
- **Jan 1, 2027, Carl:** The billing history shows in the app. The store makes the charge, so the app says that CollabRater has no control over billing disputes. Claude limited that sentence to app stores, because on the website B² is the seller itself.
- **Jan 1, 2027, Carl (from ChatGPT):** One open purchase for each account, only the store ends a subscription, and every billing request belongs to one sign-in. Testers go on without purchases (SELLING = "no"). One program.
