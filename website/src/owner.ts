// Angaben für Impressum und Datenschutz. Sie stehen in website/.env, weil das Repo öffentlich ist (Vorlage: .env.example).
const { KARTO_NAME, KARTO_STREET, KARTO_CITY, KARTO_MAIL, KARTO_PHONE } = import.meta.env;

const missing = Object.entries({ KARTO_NAME, KARTO_STREET, KARTO_CITY, KARTO_MAIL, KARTO_PHONE }).filter(([, value]) => !value).map(([key]) => key);
// Mit Platzhaltern darf die Seite nicht online gehen.
if (import.meta.env.PROD && missing.length) throw new Error(`Für das Impressum fehlen in website/.env: ${missing.join(', ')}`);

export const owner = {
  name: KARTO_NAME || '[Name]',
  street: KARTO_STREET || '[Straße und Hausnummer]',
  city: KARTO_CITY || '[Postleitzahl und Ort]',
  mail: KARTO_MAIL || '[E-Mail]',
  phone: KARTO_PHONE || '[Telefon]',
};
