import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inspection_reports/models/report.dart';
import 'package:inspection_reports/services/docx_exporter.dart';

DocxPhoto _photo(int w, int h, img.Color c, {bool alpha = false}) {
  final im = img.Image(width: w, height: h, numChannels: alpha ? 4 : 3);
  img.fill(im, color: alpha ? img.ColorRgba8(0, 0, 0, 0) : c);
  img.drawLine(im, x1: 0, y1: 0, x2: w - 1, y2: h - 1, color: img.ColorRgba8(255, 0, 0, 255), thickness: 8);
  final p = prepareImage(alpha ? img.encodePng(im) : img.encodeJpg(im))!;
  return DocxPhoto(p.jpeg, p.width, p.height);
}

void main() {
  test('fills the EP template with all fields, sections, photos and actions', () {
    final template = File('assets/report_template.docx').readAsBytesSync();
    final p1 = ReportPhoto(id: 'p1', caption: 'Rack with IP2X covers installed.\nSide panel to be replaced.');
    final p2 = ReportPhoto(id: 'p2', caption: '');
    final p3 = ReportPhoto(id: 'p3', caption: 'Extinguisher {{title}} <ok> & tagged');
    final r = Report.newDraft(inspector: 'A. Inspector')
      ..date = DateTime(2026, 12, 2)
      ..experiment = 'ALICE ITS lab'
      ..location = 'Building 1 Room 001'
      ..participants = 'A. Martin\nB. Dupont'
      ..referenceDocuments = 'EDMS folder CERN-0000012345'
      ..cernRules = ['Code C-1 – Electrical Safety Code (1990)', 'SR-C – Chemical Agents']
      ..safetyRules = 'IEC 60204-1'
      ..edmsNumber = '3531721'
      ..distribution = 'EP-SO, ALICE GLIMOS'
      ..visitType = VisitType.followUp
      ..context = 'Follow-up of the June visit.\nNew racks installed.'
      ..actionsNotes = 'Overall the lab is in good order.'
      ..sections = [
        ObservationSection(id: 's1', type: 'Electrical', notes: 'Cabling tidy.', photos: [p1, p2]),
        ObservationSection(id: 's2', type: 'Fire', photos: [p3]),
        ObservationSection(id: 's3', type: 'Mechanical'), // empty -> omitted
      ]
      ..actions = [
        ActionItem(id: 'a1', description: 'Replace side panel', responsible: 'B. Dupont'),
        ActionItem(id: 'a2', description: 'Label emergency stop', responsible: 'A. Martin', deadlineKind: DeadlineKind.twoWeeks),
        ActionItem(id: 'a3', description: 'Review cryo procedure', deadlineKind: DeadlineKind.custom, customDeadline: 'End of YETS'),
      ];

    final photos = {
      'p1': _photo(400, 300, img.ColorRgb8(90, 120, 160)),
      'p2': _photo(300, 500, img.ColorRgb8(60, 160, 90)),
      'p3': _photo(400, 300, img.ColorRgb8(0, 0, 0), alpha: true),
    };
    final bytes = buildDocx(Uint8List.fromList(template), r, photos);

    final zip = ZipDecoder().decodeBytes(bytes);
    String part(String n) => utf8.decode(zip.findFile(n)!.content as List<int>);
    final doc = part('word/document.xml');

    expect(doc, isNot(contains(RegExp(r'\{\{[A-Za-z_]+\}\}'))), reason: 'all placeholders filled');
    expect(doc, contains('ALICE ITS lab: safety visit SUMMARY'));
    expect(doc, contains('A. Inspector (EP-DI-SO)'));
    expect(doc, contains('02/12/2026'));
    expect(doc, contains('16/12/2026'), reason: 'inspection date + 2 weeks');
    const br = '</w:t><w:br/><w:t xml:space="preserve">';
    expect(doc, contains('Code C-1 – Electrical Safety Code (1990)${br}SR-C – Chemical Agents${br}IEC 60204-1'));
    expect(Report.fromJson(r.toJson()).cernRules, r.cernRules);
    expect(doc, contains('End of YETS'));
    expect(doc, contains('Electrical observations'));
    expect(doc, contains('Fire observations'));
    expect(doc, isNot(contains('Mechanical observations')));
    expect(doc, contains('Extinguisher &#123;&#123;title&#125;&#125; &lt;ok&gt; &amp; tagged'));
    expect(zip.findFile('word/media/photo3.jpeg'), isNotNull);
    expect(part('word/_rels/document.xml.rels'), contains('rIdPhoto3'));
    expect(part('docProps/core.xml'), contains('<dc:creator>A. Inspector</dc:creator>'));
    // Photos: largest dimension 10 cm (3600000 EMU). 400x300 -> 10 x 7.5 cm, 300x500 -> 6 x 10 cm.
    final extents = RegExp(r'<wp:extent cx="(\d+)" cy="(\d+)"/>').allMatches(doc).map((m) => [int.parse(m[1]!), int.parse(m[2]!)]).toList();
    expect(extents, [
      [3600000, 2700000],
      [2160000, 3600000],
      [3600000, 2700000],
    ]);

    final out = Directory('build/test_output')..createSync(recursive: true);
    File('${out.path}/template_sample.docx').writeAsBytesSync(bytes);

    // Empty report: still valid, actions table gets a "None" row.
    final empty = buildDocx(Uint8List.fromList(template), Report.newDraft(), {});
    final emptyDoc = String.fromCharCodes(ZipDecoder().decodeBytes(empty).findFile('word/document.xml')!.content as List<int>);
    expect(emptyDoc, isNot(contains(RegExp(r'\{\{[A-Za-z_]+\}\}'))));
    expect(emptyDoc, contains('Safety visit SUMMARY'));
    File('${out.path}/template_empty.docx').writeAsBytesSync(empty);
  });

  test('missing photos get a visible placeholder; XML-invalid characters are removed', () {
    final template = File('assets/report_template.docx').readAsBytesSync();
    final r = Report.newDraft(inspector: 'A. Inspector')
      ..experiment = 'Bad \u0001chars \uFFFF and lone \uD800 surrogate, ok emoji \u{1F600}'
      ..sections = [
        ObservationSection(id: 's', type: 'Electrical', photos: [ReportPhoto(id: 'gone', caption: 'lost photo')]),
      ];
    final bytes = buildDocx(Uint8List.fromList(template), r, {});
    final doc = utf8.decode(ZipDecoder().decodeBytes(bytes).findFile('word/document.xml')!.content as List<int>);
    expect(doc, contains('Electrical observations'));
    expect(doc, contains('[Photo could not be included'));
    expect(doc, contains('lost photo'));
    expect(doc, contains('Bad chars  and lone  surrogate, ok emoji \u{1F600}'));
  });

  test('legacy v1 reports migrate notes and photos', () {
    final r = Report.fromJson({
      'id': 'x',
      'inspector': 'A. Inspector',
      'date': '2026-12-02T00:00:00.000',
      'location': 'Lab 3',
      'notes': 'old notes',
      'photos': [
        {'id': 'img1', 'caption': 'c'}
      ],
      'createdAt': '2026-12-02T00:00:00.000',
      'updatedAt': '2026-12-02T00:00:00.000',
    });
    expect(r.context, 'old notes');
    expect(r.sections.single.photos.single.id, 'img1');
    expect(r.title, 'Lab 3');
    expect(r.group, 'EP-DI-SO');
  });

  test('reports saved with the old EP-SO-DI default are corrected; custom groups kept', () {
    Map<String, dynamic> json(String group) => {
          'id': 'x', 'inspector': 'A. Inspector', 'group': group, 'date': '2026-12-02T00:00:00.000',
          'createdAt': '2026-12-02T00:00:00.000', 'updatedAt': '2026-12-02T00:00:00.000',
        };
    expect(Report.fromJson(json('EP-SO-DI')).group, 'EP-DI-SO');
    expect(Report.fromJson(json('BE-ICS')).group, 'BE-ICS');
    // From version 3 on, a group typed by the user is never rewritten.
    expect(Report.fromJson({...json('EP-SO-DI'), 'version': 3}).group, 'EP-SO-DI');
  });
}
