import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const bool canDownloadFile = true;

/// Triggers a browser download of [bytes]. In iPad Safari this shows the
/// download prompt; the file lands in Files › Downloads and can be shared to
/// Mail from there.
Future<void> downloadFile(Uint8List bytes, String fileName, String mimeType) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  // Give Safari time to start the download before revoking.
  await Future<void>.delayed(const Duration(seconds: 5));
  web.URL.revokeObjectURL(url);
}

/// Web Share API with files needs a secure context (HTTPS or localhost).
bool get canShareFiles => web.window.isSecureContext;
