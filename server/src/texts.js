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
  },
};
// The other languages come from tools/languages.
for (const [language, [codeTitle, codeText, noTitle, noText, inTitle, inText]] of Object.entries(mailWords)) {
  texts[language] = {
    code: (code, minutes) => ({ subject: codeTitle, text: codeText.replace('{code}', code).replace('{minutes}', minutes) }),
    noAccount: () => ({ subject: noTitle, text: noText }),
    admitted: () => ({ subject: inTitle, text: inText }),
  };
}
export const textsFor = (language) => texts[language] ?? texts.en;
export const pickLanguage = (language) => (Object.hasOwn(texts, language ?? '') ? language : 'en');
