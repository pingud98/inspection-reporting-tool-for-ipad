# Inspection Reports — Flutter app (web first, native iPad later)

Target now: **Flutter web**, running in Safari on iPad Air 5th gen (added to Home Screen), Apple Pencil 2.
Later the same code will be built as a native iPad app, so:
- **NEVER import `dart:io`, `dart:html`, or `path_provider` in lib/.** Images are `Uint8List` bytes; files are `XFile`.
- Dart 3, Material 3, null-safe. No state-management library: `StatefulWidget` + the `ReportStore` service.
- Package name: `inspection_reports` (import as `package:inspection_reports/...`).

## Already written — DO NOT MODIFY, just use
- `lib/models/report.dart` — READ IT. Key API:
  - `Report`: inspector, group, date, experiment, location, participants, referenceDocuments, safetyRules,
    referenceNumber, edmsNumber, distribution, visitType (VisitType), context, sections (List<ObservationSection>),
    actionsNotes, actions (List<ActionItem>); getters `title`, `subject`, `allPhotos`; `deadlineText(ActionItem, formatDate)`.
  - `ObservationSection { id, type, notes, photos (List<ReportPhoto>), heading }`; `const observationTypes` (suggested types).
  - `ActionItem { id, description, responsible, deadlineKind (DeadlineKind), customDeadline }`.
  - `ReportPhoto { id, annotatedId, caption, displayId }`. Enums have `.label` extensions. `newId()`.
- `lib/services/report_store.dart` — `ReportStore`: loadAll, load, save, delete, putImage, getImage, deleteImage.
- `lib/services/docx_exporter.dart` — `exportDocx(Report, ReportStore) -> ExportedDocx`. Fills the Word template.
- `lib/services/share_service.dart` — `ShareService.shareReport(Report, ExportedDocx) -> Future<ShareOutcome>`.
- `lib/screens/annotate_photo_screen.dart` — `AnnotatePhotoScreen({required Uint8List imageBytes})` pops PNG `Uint8List`.
- `lib/screens/report_list_screen.dart`, `lib/main.dart`.

## To write
### `lib/services/share_service.dart`
`class ShareService { static Future<void> shareReport(Report r, ExportedDocx doc) }`
- Uses share_plus: `SharePlus.instance.share(ShareParams(files: [XFile.fromData(doc.bytes, mimeType: docxMimeType, name: doc.fileName)], fileNameOverrides: [doc.fileName], subject: 'Inspection report – <location> – <dd/MM/yyyy>', text: <short summary>))`.
  On iPad this opens the Share sheet where the user picks Mail → attachment is added.
- Verify the exact share_plus API in `~/.pub-cache/hosted/pub.dev/share_plus-*/lib/` before using it.

### `lib/screens/report_list_screen.dart`
AppBar "Inspection Reports"; ListView of reports (title = `report.title`, subtitle = `dd/MM/yyyy · participants first line`); tap → push editor; Dismissible (swipe left) delete with confirm dialog; FAB.extended "New report" → `Report.newDraft()`, save, push editor. Reload list after returning from editor. Empty state text when no reports.

### `lib/screens/report_editor_screen.dart` (v2 — mirrors the EP Word template)
`ReportEditorScreen({required Report report, required ReportStore store})`. Content max width 900, centred, padding 16.
Every TextField keeps Scribble (never set `scribbleEnabled: false`). Every field autosaves (debounced 600 ms, plus on pop/dispose)
by copying controllers into the model and calling `store.save`. Use `TextEditingController`s kept in maps keyed by section/action/photo id
for dynamic lists, and dispose them properly.

Sections, in this order (use a section title `Text` with `titleLarge` style, or `ExpansionTile` where noted):
1. **Visit** — Experiment / Lab (label "Experiment / Lab / equipment", helper "Report title: “<value>: safety visit SUMMARY”"),
   Location, Date (read-only; tap → showDatePicker; dd/MM/yyyy), Participants (multiline, minLines 2).
2. **Context** — `SegmentedButton<VisitType>` (Initial visit / Follow-up visit / Other), then Context (multiline, minLines 4,
   hint "When was the visit performed and why? Initial or follow-up visit; which lab, project or prototype it relates to.").
3. **Observations** — one `Card` per `ObservationSection`:
   - Type: TextField with a trailing `PopupMenuButton` listing `observationTypes` that sets the text; show `section.heading` as card title.
   - Notes (multiline, minLines 3, hint "General remarks for this section").
   - Photo buttons "Take photo" (`ImagePicker().pickImage(source: camera, maxWidth: 2400, imageQuality: 85)`) and
     "Add from library" (`pickMultiImage`, same params) → `store.putImage`, add `ReportPhoto` to THIS section.
   - Photo grid (~280 px tiles) reusing the existing `_PhotoCard` (image via FutureBuilder, field label **"Description"**
     (hint "What does the photo show? Printed under the image"), Draw / Remove drawing / Delete exactly as before).
   - Card actions: move up / move down (IconButtons), delete section (confirm dialog if it has notes or photos; delete its images from store).
   - Below the cards: `OutlinedButton.icon` "Add observation section" with a `PopupMenuButton`/menu of `observationTypes` + "Other…".
4. **Actions** — Notes (multiline, minLines 2, hint "Actions not already covered above, or ones you want to highlight").
   Then one row/card per `ActionItem`: Action (multiline), Responsible, Deadline `DropdownButtonFormField<DeadlineKind>`
   (labels from `.label`); when `twoWeeks` show helper text with the computed date (`report.deadlineText`); when `custom` show a
   TextField for `customDeadline`. Delete button per action. Button "Add action".
5. **Documentation & traceability** — `ExpansionTile` (FIRST section, initially expanded, subtitle "Prepared by, EDMS N°, references, distribution"):
   Prepared by (inspector), Group (helper "Shown as “<inspector> (<group>)”"), N° de référence, EDMS N°, Distribution (multiline),
   Reference documents (multiline, hint "EDMS safety file folder, e.g. CERN-xxxxxxxxxxxx"),
   Safety rules/codes (multiline, hint "e.g. CERN Code C1 (electrical safety)").

AppBar title "Safety visit report"; keep the existing export flow EXACTLY (`_exportAndEmail`, the "Report ready" dialog with
"Send by email" calling `ShareService.shareReport` synchronously in the tap handler, and `_handleShareResult`).

### `lib/screens/annotate_photo_screen.dart`
`AnnotatePhotoScreen({required Uint8List imageBytes})` → on Save, `Navigator.pop(context, Uint8List pngBytes)`.
- Decode image with `ui.instantiateImageCodec` to get a `ui.Image`; display with a `CustomPainter` that draws the image fitted (BoxFit.contain logic computed manually) and the strokes on top.
- Pointer handling via `Listener` (onPointerDown/Move/Up). Stroke width = base width × (stylus ? pressure clamped 0.3..1.5 : 1). Palm rejection: once a `PointerDeviceKind.stylus` event is seen, ignore `touch` pointers for drawing.
- Store stroke points in **image pixel coordinates** (convert from widget coords using the fitted rect).
- Toolbar: colours red / yellow / black / white, widths thin/medium/thick, Undo, Clear, Cancel, Save.
- Save: `ui.PictureRecorder` at the image's natural size, draw image + strokes (scaled widths), `toImage`, `toByteData(format: png)`.

### `lib/main.dart`
MaterialApp(title 'Inspection Reports', Material 3, colorSchemeSeed Colors.indigo, home: ReportListScreen()). Single `ReportStore` created in main and passed down.
