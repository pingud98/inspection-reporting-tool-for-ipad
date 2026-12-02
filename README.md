# Inspection reporting tool for iPad

A Flutter app for writing safety-inspection reports on an iPad (Air 5th gen + Apple Pencil) and emailing them as an editable Word (.docx) document.

Currently built as a **Flutter web app** (used in Safari / added to the Home Screen); the same code will later be built as a native iPad app.

## Features
- Report list (auto-saved on the device, newest first); delete a report with its bin button or by swiping left
- Follows the EP **"Rapport – Safety Visit"** Word template (`templates/EP_Inspection_report_template2.docx`):
  title, documentation & traceability table, Context, any number of "*type* observations" sections (image + description), Actions table, "Ends."
- Fields: Prepared by + Group (from a per-device inspector profile), N° de référence, EDMS N°, Distribution, Reference documents, Safety rules/codes, Experiment/Lab, Location, Date (today by default), Participants, visit type + Context, observation sections, actions (Action / Responsible / Deadline)
- Safety rules/codes: pick CERN rules in force by domain (SR, GSI, SSI and the pre-2006 Codes, IS and NS not yet replaced; no guidelines or forms), remove them with ✕, and type other standards (IEC, EN, ISO...) as free text
- Apple Pencil handwriting → text in every field (iPadOS Scribble)
- Photos from the camera or library, with descriptions; draw on photos with the Pencil (pressure-sensitive, palm rejection, undo). Photos are 10 cm on their long edge in the report.
- Export: fills the Word template → iPad Share sheet → Mail.
  Over plain HTTP the Share sheet isn't available, so the file is downloaded instead (Files › Downloads › Share › Mail).

## Layout
| Path | |
|---|---|
| `lib/models/report.dart` | Data model (versioned JSON, migrations) |
| `lib/services/report_store.dart` | IndexedDB storage (reports, images, settings) via `idb_shim`; two-phase image deletion and orphan clean-up |
| `lib/services/docx_exporter.dart` | Fills `assets/report_template.docx` (placeholders, repeated sections/rows, photos) |
| `lib/services/share_service.dart` | Share sheet / download fallback |
| `lib/screens/` | List, editor, photo annotation screens |
| `assets/branding/logo.png` | App-bar logo (CERN EP: replace with your own, see Licence) |
| `lib/data/cern_safety_rules.dart` | CERN safety domains and rules in force (generated) |
| `tool/fetch_cern_safety_rules.py` | Regenerates that list from the CERN HSE site |
| `tool/make_template.py` | Builds `assets/report_template.docx` from the original Word template |
| `tool/make_certs.sh` | Creates a private, IP-constrained CA + server certificate (never committed) |
| `tool/serve_https.py` | Hardened static HTTPS server + one-time CA setup page |
| `tool/e2e_test.py` | Headless-browser end-to-end test |

## Develop
```bash
flutter pub get
flutter analyze && flutter test
flutter build web --release --no-web-resources-cdn   # output in build/web, no runtime CDN
python3 -m http.server 8090 --bind 127.0.0.1 -d build/web
uv run --with playwright python tool/e2e_test.py /tmp/e2e photo.jpg   # end-to-end test
```

## Deploy on a site network (HTTPS)
Safari only offers Share → Mail, and keeps storage reliably, on HTTPS. Without a certificate from a CA the iPads already trust (preferable, e.g. your organisation's CA or MDM), use a private CA:

```bash
tool/make_certs.sh <server-ip>                 # keys in ~/.inspection_reports_certs (mode 600)
python3 tool/serve_https.py --host <server-ip> # app on :8443, setup page on :8080
# once every iPad is set up:
python3 tool/serve_https.py --host <server-ip> --no-setup
```
On each iPad open `http://<server-ip>:8080/` and follow the steps (see [USER_GUIDE.md](USER_GUIDE.md)).

## Security notes
- **Reports never leave the iPad** except when the user exports and sends them; the server only serves the static app.
- **CA bootstrap:** the setup page is plain HTTP and could be tampered with on the network. The server prints the CA's SHA-256 fingerprint; compare it on the iPad (certificate › More Details) before trusting it, and switch the setup page off with `--no-setup` afterwards. Better still, distribute the CA via MDM.
- **CA key:** name constraints limit the CA to the one server IP, but anyone with `ca.key` can impersonate that server. Keep it offline once the server certificate exists, or create it encrypted with `CA_PASSPHRASE_PROMPT=1 tool/make_certs.sh <ip>`.
- **Server hardening:** CSP and standard security headers, no directory listings, no dotfiles, no files outside the web root, TLS 1.2+, the host is checked against the certificate at start-up.
- **Exports:** all user text is XML-escaped (and stripped of XML-invalid characters); user text can't create template placeholders.
- **Data safety:** edits autosave (and flush when the app is backgrounded); save failures show a banner; photos are deleted only after the report no longer references them; orphaned images are cleaned up at start-up; one unreadable record doesn't hide the others; an export with an unreadable photo shows a marker and a warning.

### Known limitations
- No app lock: anyone with the unlocked iPad can read the reports. Use the iPad passcode.
- No backup/restore of all reports yet: export reports you need to keep.
- Editing the same report in two tabs at once is not detected (last save wins).
- Browser storage can be evicted by Safari when the site is used in a tab; the app warns if storage is not persistent. Use it from the Home Screen icon.
- Fonts are loaded from Google Fonts (allowed in the CSP); bundle a font to remove that dependency.
- The native (non-web) storage backend is not implemented yet and fails loudly on purpose.
- Orphaned-image clean-up is skipped while any stored report is unreadable (it never risks deleting evidence it can't account for); such records are kept, not deleted.
- The plain-HTTP CA setup page is a residual risk even with the fingerprint check; prefer MDM or an already-trusted CA, and use `--no-setup` after provisioning.

## Updating the Word template
Edit the original in `templates/`, then regenerate the app's master (it locates paragraphs by Word's `w14:paraId`, so keep the edited paragraphs' IDs or update the script):
```bash
python3 tool/make_template.py templates/EP_Inspection_report_template2.docx assets/report_template.docx
```

## Updating the CERN safety rules list
The list comes from [hse.cern/safety-rules](https://hse.cern/safety-rules/). To refresh it (reports keep the rules already picked):
```bash
python3 tool/fetch_cern_safety_rules.py   # rewrites lib/data/cern_safety_rules.dart
git diff lib/data/                        # review, then rebuild
```

## Roadmap
- Native iPad build (Mac/Codemagic + TestFlight) with a persistent native store
- Backup/restore of all reports; optional app lock

## Licence
Code: [MIT](LICENSE). The Word templates, the app logo and the logos in the templates are not covered by the code licence; see [NOTICE](NOTICE).

### Logos: bring your own
The CERN logo, and the CERN EP and HSE logos (in `assets/branding/logo.png` and the Word templates), belong to CERN and may only be used by CERN. If you reuse this app, bring your own logo:
replace `assets/branding/logo.png` (shown in the app bar; a square PNG with a transparent background works best), the browser icon and Home Screen icons in `web/favicon.png` and `web/icons/` and the logos in your own Word template, then regenerate `assets/report_template.docx` as described above.
