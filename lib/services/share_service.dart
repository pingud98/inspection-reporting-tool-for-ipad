import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../models/report.dart';
import 'docx_exporter.dart';
import 'file_download.dart';

/// How the exported report left the app.
enum ShareOutcome {
  /// The share sheet reported that the report was shared.
  shared,

  /// The share sheet was dismissed without sharing.
  dismissed,

  /// Sharing was unavailable or failed, so the file was downloaded instead.
  downloaded,
}

/// Shares an exported report through the platform share sheet, falling back to
/// a direct file download on the web when sharing is unavailable.
class ShareService {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');

  static Future<ShareOutcome> shareReport(Report r, ExportedDocx doc) async {
    final date = _dateFormat.format(r.date);
    final location = r.subject.isEmpty ? 'Report' : r.subject;
    final subject = 'Safety visit report – $location – $date';
    final inspector = r.inspector.trim();
    final summary = inspector.isEmpty
        ? 'Safety visit report for $location on $date.'
        : 'Safety visit report for $location on $date, conducted by $inspector.';

    if (canShareFiles) {
      try {
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                doc.bytes,
                mimeType: docxMimeType,
                name: doc.fileName,
              ),
            ],
            fileNameOverrides: [doc.fileName],
            subject: subject,
            text: summary,
            // The download fallback below is handled here so the outcome is
            // known to the caller.
            downloadFallbackEnabled: false,
            mailToFallbackEnabled: false,
          ),
        );
        return result.status == ShareResultStatus.dismissed
            ? ShareOutcome.dismissed
            : ShareOutcome.shared;
      } catch (_) {
        if (canDownloadFile) {
          await downloadFile(doc.bytes, doc.fileName, docxMimeType);
          return ShareOutcome.downloaded;
        }
        rethrow;
      }
    }

    if (canDownloadFile) {
      await downloadFile(doc.bytes, doc.fileName, docxMimeType);
      return ShareOutcome.downloaded;
    }

    throw UnsupportedError(
      'Sharing files and downloading are not supported on this platform.',
    );
  }
}
