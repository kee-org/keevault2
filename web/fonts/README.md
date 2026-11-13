# Self-hosted fallback fonts

Flutter web downloads Noto fonts from `fonts.gstatic.com` on demand for glyphs that Roboto lacks. That fails offline and
under the content security policy (`font-src 'self'`), so the web app is configured with `fontFallbackBaseUrl: 'fonts/s/'`
(see `web/flutter_bootstrap.js`) and the files live here, in the same relative layout as on gstatic.

- Fonts: Noto Color Emoji, Noto Sans Symbols, Noto Sans Symbols 2, Noto Sans Math and Noto Sans (the Latin subset the
  engine asks for), 21 files, about 2.9 MB. Licence: SIL Open Font License 1.1 (https://openfontlicense.org/).
- Reproduce or extend: `dart run tool/fetch_fallback_fonts.dart [--groups=...] [--list]`. The paths contain a version
  (`v32`) taken from the engine's own list, so rerun it when Flutter is upgraded; stale files can then be deleted.
- Not included: all other scripts (about 140 more groups; Chinese, Japanese and Korean are 100+ files each). Text in those
  scripts shows as boxes in the web app until the relevant group is added. The native desktop apps use system fonts and are
  unaffected.
- The service worker precaches everything here (spec 8.6.2), so the size counts towards the precache budget.
