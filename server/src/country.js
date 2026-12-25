// Decides by where the person is, never by language, name or nationality.
// place: { country, region } from the network. storeCountry: from the app store, may be missing.
export function checkCountry(config, place, storeCountry) {
  const country = place.country?.toUpperCase();
  const region = place.region ? `${country}-${place.region.toUpperCase()}` : null;
  const store = storeCountry?.toUpperCase();
  const known = /^[A-Z]{2}$/.test(country ?? '') && country !== 'XX';

  if (known && config.blockedCountries.includes(country)) return 'blocked';
  if (region && config.blockedRegions.includes(region)) return 'blocked';
  if (!known) return 'review';
  if (!config.allowedCountries.includes(country)) return 'blocked';
  if (store && store !== country) return 'review';
  return 'ok';
}
