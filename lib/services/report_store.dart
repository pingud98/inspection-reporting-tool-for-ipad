import 'dart:convert';
import 'dart:typed_data';

import 'package:idb_shim/idb_client_memory.dart';

import '../models/report.dart';
import 'idb_factory.dart';

/// The person filling in reports on this device (pre-fills "Prepared by").
class InspectorProfile {
  final String name;
  final String group;
  const InspectorProfile({this.name = '', this.group = defaultGroup});
  bool get isSet => name.trim().isNotEmpty;
}

/// Result of [ReportStore.loadAll]: the readable reports plus how many stored
/// records could not be read (they are kept untouched, never deleted).
class LoadResult {
  final List<Report> reports;
  final int unreadable;
  const LoadResult(this.reports, this.unreadable);
}

/// Persists reports and their images in IndexedDB (browser) or an
/// IndexedDB-compatible store (native, later). Images live in a separate
/// object store so the report list loads without pulling image bytes.
class ReportStore {
  static const _dbName = 'inspection_reports';
  static const _reports = 'reports';
  static const _images = 'images';
  static const _settings = 'settings';

  final IdbFactory _factory;
  Database? _db;

  ReportStore([IdbFactory? factory]) : _factory = factory ?? platformIdbFactory();

  /// In-memory store for tests.
  factory ReportStore.memory() => ReportStore(newIdbFactoryMemory());

  Future<Database> get _database async => _db ??= await _factory.open(
        _dbName,
        version: 2, // v2: settings store
        onUpgradeNeeded: (e) {
          final db = e.database;
          if (!db.objectStoreNames.contains(_reports)) db.createObjectStore(_reports);
          if (!db.objectStoreNames.contains(_images)) db.createObjectStore(_images);
          if (!db.objectStoreNames.contains(_settings)) db.createObjectStore(_settings);
        },
      );

  /// All readable reports, most recently updated first. A corrupt record does
  /// not hide the others; it is counted in [LoadResult.unreadable].
  Future<LoadResult> loadAll() async {
    final db = await _database;
    final txn = db.transaction(_reports, idbModeReadOnly);
    final values = await txn.objectStore(_reports).getAll();
    await txn.completed;
    final list = <Report>[];
    var unreadable = 0;
    for (final v in values) {
      try {
        list.add(Report.fromJson(jsonDecode(v as String) as Map<String, dynamic>));
      } catch (_) {
        unreadable++;
      }
    }
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return LoadResult(list, unreadable);
  }

  Future<Report?> load(String id) async {
    final db = await _database;
    final txn = db.transaction(_reports, idbModeReadOnly);
    final v = await txn.objectStore(_reports).getObject(id);
    await txn.completed;
    return v == null ? null : Report.fromJson(jsonDecode(v as String) as Map<String, dynamic>);
  }

  /// Saves [r] and bumps its updatedAt. Throws if the write fails.
  Future<void> save(Report r) async {
    r.updatedAt = DateTime.now();
    final db = await _database;
    final txn = db.transaction(_reports, idbModeReadWrite);
    await txn.objectStore(_reports).put(jsonEncode(r.toJson()), r.id);
    await txn.completed;
  }

  /// Deletes the report and all its images in one transaction.
  Future<void> delete(Report r) async {
    final db = await _database;
    final txn = db.transaction([_reports, _images], idbModeReadWrite);
    await txn.objectStore(_reports).delete(r.id);
    final images = txn.objectStore(_images);
    for (final p in r.allPhotos) {
      await images.delete(p.id);
      if (p.annotatedId != null) await images.delete(p.annotatedId!);
    }
    await txn.completed;
  }

  /// Stores image bytes and returns the new image id.
  Future<String> putImage(Uint8List bytes) async {
    final id = newId();
    final db = await _database;
    final txn = db.transaction(_images, idbModeReadWrite);
    await txn.objectStore(_images).put(bytes, id);
    await txn.completed;
    return id;
  }

  Future<Uint8List?> getImage(String id) async {
    final db = await _database;
    final txn = db.transaction(_images, idbModeReadOnly);
    final v = await txn.objectStore(_images).getObject(id);
    await txn.completed;
    if (v == null) return null;
    if (v is Uint8List) return v;
    return Uint8List.fromList((v as List).cast<int>());
  }

  /// Deletes image bytes. Callers must first save the report without the
  /// reference (see [saveThenDeleteImages]) so a crash can't leave a report
  /// pointing at a missing image.
  Future<void> deleteImage(String id) async {
    final db = await _database;
    final txn = db.transaction(_images, idbModeReadWrite);
    await txn.objectStore(_images).delete(id);
    await txn.completed;
  }

  /// Two-phase removal: persist [r] (which no longer references [imageIds]),
  /// and only then delete the image bytes. If the save throws, nothing is
  /// deleted. Leftovers from a crash in between are removed by
  /// [collectGarbage].
  Future<void> saveThenDeleteImages(Report r, Iterable<String> imageIds) async {
    await save(r);
    final ids = imageIds.toList();
    if (ids.isEmpty) return;
    final db = await _database;
    final txn = db.transaction(_images, idbModeReadWrite);
    final store = txn.objectStore(_images);
    for (final id in ids) {
      await store.delete(id);
    }
    await txn.completed;
  }

  /// Deletes images that no saved report references (left behind if the app
  /// was closed between storing a photo and saving its report). Run once at
  /// startup, before any editor is open. Does nothing if any report record is
  /// unreadable, so images of a report we can't parse are never touched.
  Future<int> collectGarbage() async {
    final result = await loadAll();
    if (result.unreadable > 0) return 0;
    final referenced = <String>{
      for (final r in result.reports)
        for (final p in r.allPhotos) ...[p.id, if (p.annotatedId != null) p.annotatedId!],
    };
    final db = await _database;
    final txn = db.transaction(_images, idbModeReadWrite);
    final store = txn.objectStore(_images);
    final keys = await store.getAllKeys();
    var removed = 0;
    for (final k in keys) {
      if (!referenced.contains(k)) {
        await store.delete(k);
        removed++;
      }
    }
    await txn.completed;
    return removed;
  }

  // --- Settings --------------------------------------------------------------

  Future<String?> _getSetting(String key) async {
    final db = await _database;
    final txn = db.transaction(_settings, idbModeReadOnly);
    final v = await txn.objectStore(_settings).getObject(key);
    await txn.completed;
    return v as String?;
  }

  Future<void> _putSetting(String key, String value) async {
    final db = await _database;
    final txn = db.transaction(_settings, idbModeReadWrite);
    await txn.objectStore(_settings).put(value, key);
    await txn.completed;
  }

  Future<InspectorProfile> loadProfile() async => InspectorProfile(
        name: await _getSetting('inspectorName') ?? '',
        group: await _getSetting('inspectorGroup') ?? defaultGroup,
      );

  Future<void> saveProfile(InspectorProfile p) async {
    await _putSetting('inspectorName', p.name.trim());
    await _putSetting('inspectorGroup', p.group.trim());
  }
}
