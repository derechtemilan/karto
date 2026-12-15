// Sprache der Demo. Auf einer Seite gibt es immer nur eine, deshalb reicht ein Wert für alle Dateien.
export type Lang = 'de' | 'en';
let now: Lang = 'de';
export const speak = (lang: Lang) => { now = lang; };
/** Die Wörter sind dieselben wie in App/Resources/Localizable.xcstrings. */
export const t = <T>(de: T, en: T): T => (now === 'en' ? en : de);
