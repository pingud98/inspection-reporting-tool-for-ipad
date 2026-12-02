# Inspection Reports — User Guide

This guide shows you how to use the Inspection Reports web app on your iPad Air in Safari, with Apple Pencil.

## Set it up once
The app is served over HTTPS from a server on your site network; ask the person who set it up for its address (`<server-address>` below).

1. In Safari, open `http://<server-address>:8080/`.
2. Tap **Download certificate**, then open Settings > Profile Downloaded. Before tapping Install, tap the certificate > **More Details** and check the **SHA-256** fingerprint matches the one your IT colleague gives you (shown on the server's screen). If it doesn't match, stop and ask. Then tap **Install**.
3. Open Settings > General > About > Certificate Trust Settings and switch on **Inspection Reports Local CA**.
4. Open `https://<server-address>:8443/`.
5. Tap **Share**, then **Add to Home Screen**.
6. From now on, always open it from the Home Screen icon. That keeps your reports stored safely on the iPad.

## Your name
The first time you tap **New report**, the app asks for your name and group (e.g. EP-DI-SO). They pre-fill "Prepared by" on every new report. Change them any time with the badge icon at the top of the report list.

## Reports
- Reports are saved automatically on your iPad as you type. If saving ever fails, a red banner says so: export the report straight away to keep a copy.
- If a yellow banner says the browser may delete reports when space is low, open the app from its Home Screen icon instead of a Safari tab.
- The list shows all reports, newest first.
- To delete a report, swipe it to the left.

## Start a new report
Tap **New report**. The editor is organised top to bottom:

1. **Documentation & traceability** (at the top, open by default; tap the heading to fold it away). Prepared by and Group (from your profile), N° de référence (N/A), EDMS N°, Distribution, Reference documents (EDMS safety file folder) and Safety rules/codes (e.g. CERN Code C1).
2. **Visit** — add Experiment / Lab / equipment (used in the report title), Location, Date (today by default), and Participants.
3. **Context** — choose **Initial visit**, **Follow-up visit**, or **Other**, then describe when and why the visit was done.
4. **Observations** — one card per observation type. Choose General, Electrical, Mechanical, Fire, Cryogenic, Gas, Chemical, Radiation, Laser, Lifting, or type your own. Each card has notes and photos. Cards can be moved up/down or deleted; use **Add observation section** for a new one. Empty sections are left out of the report.
5. **Actions** — optional notes, then **Add action** for each action: Action, Responsible and Deadline (*Before operation*, *Before next inspection*, *Inspection date + 2 weeks* — the actual date is filled in for you — or *Other* to type your own). If there are no actions, the table in the report says "None".

## Using Apple Pencil
Write by hand directly in any text field and your handwriting becomes typed text (iPad Scribble). You can also use the on-screen keyboard.

## Photos
In each observation card:
- **Take photo** opens the camera; **Add from library** picks existing photos.
- Fill in the photo's **Description** — it is printed under the image in the report (image + description).
- Tap **Draw** to mark up the photo with Apple Pencil: colours, line width, undo, clear, save. **Remove drawing** restores the original.

## Send by email
1. Tap the envelope icon at the top.
2. Wait for **Report ready**.
3. Tap **Send by email** and choose **Mail** from the share sheet. The Word document (EP "Rapport – Safety Visit" format) is attached.

The Word file can be edited in Microsoft Word before or after sending. If a photo could not be included, the "Report ready" box says which one, and the document shows a marker in its place.

## Important
- Reports stay only on this iPad. Export important ones by email.
- Deleting Safari website data deletes your reports.
