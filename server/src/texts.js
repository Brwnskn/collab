import { mailWords } from './mail-words.js';

// Email wording. Add a language by adding a block. The app holds its own wording.
const texts = {
  en: {
    code: (code, minutes) => ({
      subject: 'Your CollabRater code',
      text: `Your CollabRater code is ${code}\n\nIt works for ${minutes} minutes. Do not share it with anyone.\n\nIf you did not ask for this code, ignore this email.`,
    }),
    noAccount: () => ({
      subject: 'CollabRater sign-in',
      text: 'Someone tried to sign in to CollabRater with this email, but it has no account yet.\n\nIf that was you, open the app and choose Create account. If not, ignore this email.',
    }),
    admitted: () => ({
      subject: 'Your CollabRater account is ready',
      text: 'It is your turn. Open CollabRater and sign in with this email.',
    }),
    unused: (date) => ({
      subject: 'Your CollabRater account will be deleted soon',
      text: `You have not used CollabRater for more than 5 months. Accounts that are not used for 6 months are deleted.\n\nDeletion date: {date}\n\nTo keep your account, open CollabRater and sign in before that day. If you no longer want it, you don’t need to do anything.\n\nThe chats on your device are not deleted.`.replace('{date}', date),
    }),
  },
  de: {
    code: (code, minutes) => ({
      subject: 'Dein CollabRater-Code',
      text: `Dein CollabRater-Code lautet ${code}\n\nEr gilt ${minutes} Minuten. Gib ihn an niemanden weiter.\n\nWenn du keinen Code angefordert hast, ignoriere diese E-Mail.`,
    }),
    noAccount: () => ({
      subject: 'CollabRater-Anmeldung',
      text: 'Jemand wollte sich mit dieser E-Mail-Adresse bei CollabRater anmelden, aber es gibt dafür noch kein Konto.\n\nWenn du das warst, öffne die App und wähle „Konto erstellen“. Wenn nicht, ignoriere diese E-Mail.',
    }),
    admitted: () => ({
      subject: 'Dein CollabRater-Konto ist bereit',
      text: 'Du bist an der Reihe. Öffne CollabRater und melde dich mit dieser E-Mail-Adresse an.',
    }),
    unused: (date) => ({
      subject: 'Dein CollabRater-Konto wird bald gelöscht',
      text: `Du hast CollabRater seit mehr als 5 Monaten nicht benutzt. Konten, die 6 Monate lang nicht benutzt werden, werden gelöscht.\n\nLöschdatum: {date}\n\nWenn du dein Konto behalten möchtest, öffne CollabRater und melde dich vor diesem Tag an. Wenn du es nicht mehr möchtest, musst du nichts tun.\n\nDie Chats auf deinem Gerät werden nicht gelöscht.`.replace('{date}', date),
    }),
  },
};
// The other languages come from tools/languages.
for (const [language, [codeTitle, codeText, noTitle, noText, inTitle, inText, unusedTitle, unusedText]] of Object.entries(mailWords)) {
  texts[language] = {
    code: (code, minutes) => ({ subject: codeTitle, text: codeText.replace('{code}', code).replace('{minutes}', minutes) }),
    noAccount: () => ({ subject: noTitle, text: noText }),
    admitted: () => ({ subject: inTitle, text: inText }),
    unused: (date) => ({ subject: unusedTitle, text: unusedText.replace('{date}', date) }),
  };
}
// A date the way each language writes it. The app's name for Traditional Chinese has a low line, the standard has a dash.
export const dateFor = (language, ms) => new Intl.DateTimeFormat(language.replace('_', '-'), { dateStyle: 'long', timeZone: 'UTC' }).format(ms);
export const textsFor = (language) => texts[language] ?? texts.en;
export const pickLanguage = (language) => (Object.hasOwn(texts, language ?? '') ? language : 'en');
