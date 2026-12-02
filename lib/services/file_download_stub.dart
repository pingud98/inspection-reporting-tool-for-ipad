import 'dart:typed_data';

/// Whether the platform supports direct file download (web only).
const bool canDownloadFile = false;

/// Saves [bytes] as a file download. Only implemented on web.
Future<void> downloadFile(Uint8List bytes, String fileName, String mimeType) async {
  throw UnsupportedError('downloadFile is only supported on web');
}

/// True when the Web Share API can share files (secure context on iPad Safari).
bool get canShareFiles => true;
