# Import test fixtures

Sample export files for the non-native importers. Every value is fake: domains are
`example.com`/`example.org`/`example.net`, card numbers are the standard `4111…` test number, TOTP secrets are the
well-known `JBSWY3DPEHPK3PXP` example, and keys are labelled as not real.

Formats that are zip files in real life (Dashlane, 1Password 1PUX) are stored unzipped in `*_contents/` folders so they
can be reviewed and edited. Tests zip them in memory with `package:archive` (already a dependency), so no binary files
are committed.

| Folder | File | What it covers |
| --- | --- | --- |
| `generic_csv/` | `basic.csv` | Kee Vault 1 columns plus optional `Group` (one level, plus a `Home/Network` value) and `Tags` |
| | `kv1_column_order.csv` | The exact column order Kee Vault 1 documents (`UserName, Password, URL, Title, Notes`); a quoted comma and escaped quote |
| | `custom_columns.csv` | `User Name` alias, extra columns become custom fields (`PIN` should be protected), `uuid` ignored |
| | `header_case_and_spacing.csv` | Header names in odd case with surrounding spaces |
| | `semicolon_delimited.csv` | `;` separated (spreadsheets in many European locales), quoted separators |
| | `bom_crlf_multiline_unicode.csv` | UTF-8 BOM, CRLF, quoted multi-line notes, blank line, CJK and emoji, trailing spaces |
| | `windows1252_encoded.csv` | Not valid UTF-8 (`é`, `ï`, `£` as single bytes): must fall back to Windows-1252 and warn |
| | `utf16le_tab_separated.txt` | UTF-16LE with BOM, tab separated (Excel "Unicode Text") |
| | `ragged_rows.csv` | Rows with too few and too many fields: reported as warnings, never silently misaligned |
| | `missing_required_column.csv` | No `UserName` column: must be rejected with a message naming the missing column |
| | `header_only.csv` | No data rows: "nothing to import" |
| `chrome/` | `chrome_passwords.csv` | Chrome / Google Password Manager / Edge / Brave: `name,url,username,password,note`; `android://…@package/` URLs (with and without a name), empty username, quoted multi-line note |
| | `chrome_passwords_no_note_column.csv` | Older Chromium exports without `note` |
| `firefox/` | `firefox_logins.csv` | Firefox desktop: `httpRealm`, `formActionOrigin`, millisecond timestamps, the `chrome://FirefoxAccounts` row that must be skipped, empty username |
| `apple/` | `apple_passwords.csv` | Apple Passwords (macOS / iCloud for Windows): `Title,URL,Username,Password,Notes,OTPAuth`, SHA-256 8-digit TOTP, entry without URL |
| | `safari_legacy_url_header.csv` | Older Safari export using `Url` |
| `lastpass/` | `lastpass_export.csv` | `url,username,password,totp,extra,name,grouping,fav`; `\` nested groups, `(none)`, HTML-encoded `&amp;`, secure notes (`http://sn`) plain and typed (`NoteType:Credit Card`, `NoteType:Server`), favourite |
| `dashlane/` | `zip_contents/*.csv` | Current Dashlane export (a zip of CSVs): `credentials.csv` (`username2`, `otpSecret`, `category`), `securenotes.csv`, `payments.csv`, `ids.csv`, `personalInfo.csv` |
| | `credentials_otpurl_variant.csv` | Credentials file with `otpUrl` instead of `otpSecret` |
| | `legacy_export.json` | The old JSON export Kee Vault 1 supported (`AUTHENTIFIANT`, `SECURENOTE`) |
| `onepassword/` | `1password8_export.csv` | 1Password 8 CSV: `Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes` |
| | `1pux_contents/` | 1PUX: `export.attributes`, `export.data` (two vaults; login with TOTP, guarded field, date, email and password history; secure note; archived login; credit card; Document with attachment) and `files/<documentId>__<fileName>` |
| `bitwarden/` | `bitwarden_export.json` | Unencrypted JSON: folders (one nested with `/`), login with multiple URIs incl. `androidapp://`, all four custom field types, raw and `otpauth://` TOTP, password history, secure note, card, identity, SSH key, an item with `deletedDate` (trash) |
| | `bitwarden_export.csv` | Personal CSV: `fields` as `name: value` lines, comma-separated `login_uri` |
| | `bitwarden_org_export.csv` | Organisation CSV: `collections` instead of `folder`, no `favorite` |
| | `bitwarden_encrypted_pbkdf2.json` | Password-protected export of `bitwarden_export.json` (password `fixture-password`, PBKDF2 5,000 iterations). Regenerate with `node tool/import_fixtures/make_bitwarden_encrypted.mjs` |
| `cxf/` | `cxf_export.json` | FIDO Credential Exchange Format, the data behind Apple Passwords' iOS 26 "Export Data to Another App": login + TOTP + note, a passkey (not importable, must be counted as skipped), Wi-Fi |

The CXF sample follows the FIDO review draft and has not been checked against data from a real iOS 26 export. Replace it
with a sanitised real capture during Phase 4 of the plan.
