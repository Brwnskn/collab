// The age check is its own piece so student accounts can be added later.
// The birth month and year are used here once and never stored.
//
// We ask for month and year only, so in the month someone turns 18 we cannot
// tell whether the birthday has passed. We wait until that month is over.
export function isAdult(birthYear, birthMonth, now) {
  const today = new Date(now);
  const months = (today.getUTCFullYear() - birthYear) * 12 + (today.getUTCMonth() + 1 - birthMonth);
  return months > 18 * 12;
}

export function validBirth(birthYear, birthMonth, now) {
  const year = new Date(now).getUTCFullYear();
  return Number.isInteger(birthYear) && Number.isInteger(birthMonth)
    && birthMonth >= 1 && birthMonth <= 12 && birthYear >= year - 120 && birthYear <= year;
}
