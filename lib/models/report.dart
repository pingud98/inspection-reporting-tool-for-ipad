import 'package:uuid/uuid.dart';

const defaultGroup = 'EP-DI-SO';

/// Earlier versions defaulted to this (wrong) group code; migrated on load.
const _legacyDefaultGroup = 'EP-SO-DI';
const defaultReferenceNumber = 'N/A';
const _uuid = Uuid();

String newId() => _uuid.v4();

/// Suggested observation section types (from the EP inspection template).
const observationTypes = [
  'General',
  'Electrical',
  'Mechanical',
  'Fire',
  'Cryogenic',
  'Gas',
  'Chemical',
  'Radiation',
  'Laser',
  'Lifting',
];

enum VisitType { initial, followUp, other }

extension VisitTypeLabel on VisitType {
  String get label => switch (this) {
        VisitType.initial => 'Initial visit',
        VisitType.followUp => 'Follow-up visit',
        VisitType.other => 'Other',
      };
}

/// Deadline presets from the template's Actions table.
enum DeadlineKind { beforeOperation, beforeNextInspection, twoWeeks, custom }

extension DeadlineKindLabel on DeadlineKind {
  String get label => switch (this) {
        DeadlineKind.beforeOperation => 'Before operation',
        DeadlineKind.beforeNextInspection => 'Before next inspection',
        DeadlineKind.twoWeeks => 'Inspection date + 2 weeks',
        DeadlineKind.custom => 'Other (type below)',
      };
}

class ReportPhoto {
  /// Key of the original image bytes in [ReportStore].
  String id;

  /// Key of the annotated (pencil drawing) PNG in [ReportStore], or null.
  String? annotatedId;

  /// Description printed under the image in the report.
  String caption;

  ReportPhoto({required this.id, this.annotatedId, this.caption = ''});

  /// The image to show and export: annotated version if present.
  String get displayId => annotatedId ?? id;

  Map<String, dynamic> toJson() => {'id': id, 'annotatedId': annotatedId, 'caption': caption};

  factory ReportPhoto.fromJson(Map<String, dynamic> j) => ReportPhoto(
        id: j['id'] as String,
        annotatedId: j['annotatedId'] as String?,
        caption: (j['caption'] as String?) ?? '',
      );
}

/// One "`<type>` observations" section: free text plus photos (image + description).
class ObservationSection {
  String id;
  String type; // e.g. "Electrical" -> heading "Electrical observations"
  String notes;
  List<ReportPhoto> photos;

  ObservationSection({required this.id, this.type = 'General', this.notes = '', List<ReportPhoto>? photos})
      : photos = photos ?? [];

  String get heading => '${type.trim().isEmpty ? 'General' : type.trim()} observations';

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'notes': notes,
        'photos': photos.map((p) => p.toJson()).toList(),
      };

  factory ObservationSection.fromJson(Map<String, dynamic> j) => ObservationSection(
        id: j['id'] as String,
        type: (j['type'] as String?) ?? 'General',
        notes: (j['notes'] as String?) ?? '',
        photos: _list(j['photos']).map(ReportPhoto.fromJson).toList(),
      );
}

class ActionItem {
  String id;
  String description;
  String responsible;
  DeadlineKind deadlineKind;
  String customDeadline;

  ActionItem({
    required this.id,
    this.description = '',
    this.responsible = '',
    this.deadlineKind = DeadlineKind.beforeOperation,
    this.customDeadline = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'description': description,
        'responsible': responsible,
        'deadlineKind': deadlineKind.name,
        'customDeadline': customDeadline,
      };

  factory ActionItem.fromJson(Map<String, dynamic> j) => ActionItem(
        id: j['id'] as String,
        description: (j['description'] as String?) ?? '',
        responsible: (j['responsible'] as String?) ?? '',
        deadlineKind: DeadlineKind.values.asNameMap()[j['deadlineKind']] ?? DeadlineKind.beforeOperation,
        customDeadline: (j['customDeadline'] as String?) ?? '',
      );
}

class Report {
  String id;

  // --- Header / traceability ---
  String inspector; // "Prepared by"
  String group; // shown in brackets after the inspector, e.g. EP-DI-SO
  DateTime date;
  String experiment; // "Experiment/Lab/etc" in the title
  String location;
  String participants;
  String referenceDocuments; // EDMS safety file folder
  /// CERN safety rules picked from the list, as "REF – Title" lines.
  List<String> cernRules;
  String safetyRules; // other standards, free text (e.g. IEC 60204-1)
  String referenceNumber; // "N° de référence"
  String edmsNumber;
  String distribution;

  // --- Body ---
  VisitType visitType;
  String context; // when was the visit performed and why
  List<ObservationSection> sections;
  String actionsNotes;
  List<ActionItem> actions;

  DateTime createdAt;
  DateTime updatedAt;

  Report({
    required this.id,
    required this.inspector,
    this.group = defaultGroup,
    required this.date,
    this.experiment = '',
    this.location = '',
    this.participants = '',
    this.referenceDocuments = '',
    List<String>? cernRules,
    this.safetyRules = '',
    this.referenceNumber = defaultReferenceNumber,
    this.edmsNumber = '',
    this.distribution = '',
    this.visitType = VisitType.initial,
    this.context = '',
    List<ObservationSection>? sections,
    this.actionsNotes = '',
    List<ActionItem>? actions,
    required this.createdAt,
    required this.updatedAt,
  })  : sections = sections ?? [],
        actions = actions ?? [],
        cernRules = cernRules ?? [];

  /// A new report pre-filled with the device's inspector profile.
  factory Report.newDraft({String inspector = '', String group = defaultGroup}) {
    final now = DateTime.now();
    return Report(
      id: newId(),
      inspector: inspector,
      group: group,
      date: DateTime(now.year, now.month, now.day),
      sections: [ObservationSection(id: newId(), type: 'General')],
      createdAt: now,
      updatedAt: now,
    );
  }

  /// All photos across all sections.
  Iterable<ReportPhoto> get allPhotos => sections.expand((s) => s.photos);

  /// Subject of the visit: experiment/lab, falling back to the location.
  String get subject {
    if (experiment.trim().isNotEmpty) return experiment.trim();
    if (location.trim().isNotEmpty) return location.trim();
    return '';
  }

  /// Title shown in the report list.
  String get title => subject.isEmpty ? 'Untitled inspection' : subject;

  /// "Safety rules/codes" as written in the report: the picked CERN rules,
  /// then the free-text standards.
  String get safetyRulesText => [
        ...cernRules,
        if (safetyRules.trim().isNotEmpty) safetyRules.trim(),
      ].join('\n');

  /// Text for an action's deadline, resolving "inspection date + 2 weeks".
  String deadlineText(ActionItem a, String Function(DateTime) formatDate) => switch (a.deadlineKind) {
        DeadlineKind.beforeOperation => 'Before operation',
        DeadlineKind.beforeNextInspection => 'Before next inspection',
        DeadlineKind.twoWeeks => formatDate(date.add(const Duration(days: 14))),
        DeadlineKind.custom => a.customDeadline,
      };

  Map<String, dynamic> toJson() => {
        'version': 4,
        'id': id,
        'inspector': inspector,
        'group': group,
        'date': date.toIso8601String(),
        'experiment': experiment,
        'location': location,
        'participants': participants,
        'referenceDocuments': referenceDocuments,
        'cernRules': cernRules,
        'safetyRules': safetyRules,
        'referenceNumber': referenceNumber,
        'edmsNumber': edmsNumber,
        'distribution': distribution,
        'visitType': visitType.name,
        'context': context,
        'sections': sections.map((s) => s.toJson()).toList(),
        'actionsNotes': actionsNotes,
        'actions': actions.map((a) => a.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Report.fromJson(Map<String, dynamic> j) {
    final sections = _list(j['sections']).map(ObservationSection.fromJson).toList();
    // Version 1 stored a flat photo list and "notes": migrate.
    final legacyPhotos = _list(j['photos']).map(ReportPhoto.fromJson).toList();
    if (sections.isEmpty) {
      sections.add(ObservationSection(id: newId(), type: 'General', photos: legacyPhotos));
    }
    return Report(
      id: j['id'] as String,
      inspector: (j['inspector'] as String?) ?? '',
      group: _migrateGroup(j['group'] as String?, (j['version'] as num?)?.toInt() ?? 1),
      date: DateTime.parse(j['date'] as String),
      experiment: (j['experiment'] as String?) ?? '',
      location: (j['location'] as String?) ?? '',
      participants: (j['participants'] as String?) ?? '',
      referenceDocuments: (j['referenceDocuments'] as String?) ?? '',
      cernRules: ((j['cernRules'] as List?) ?? const []).whereType<String>().toList(),
      safetyRules: (j['safetyRules'] as String?) ?? '',
      referenceNumber: (j['referenceNumber'] as String?) ?? defaultReferenceNumber,
      edmsNumber: (j['edmsNumber'] as String?) ?? '',
      distribution: (j['distribution'] as String?) ?? '',
      visitType: VisitType.values.asNameMap()[j['visitType']] ?? VisitType.initial,
      context: (j['context'] as String?) ?? (j['notes'] as String?) ?? '',
      sections: sections,
      actionsNotes: (j['actionsNotes'] as String?) ?? '',
      actions: _list(j['actions']).map(ActionItem.fromJson).toList(),
      createdAt: DateTime.parse(j['createdAt'] as String),
      updatedAt: DateTime.parse(j['updatedAt'] as String),
    );
  }
}

List<Map<String, dynamic>> _list(Object? v) =>
    ((v as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

/// Reports saved before version 3 used the wrong default group code; only
/// those are corrected, so a group typed by the user later is never changed.
String _migrateGroup(String? g, int version) {
  if (g == null) return defaultGroup;
  if (version < 3 && g == _legacyDefaultGroup) return defaultGroup;
  return g;
}
