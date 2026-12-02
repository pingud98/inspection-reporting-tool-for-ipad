import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:inspection_reports/models/report.dart';
import 'package:inspection_reports/services/report_store.dart';

void main() {
  test('save, load, images and delete round-trip', () async {
    final store = ReportStore.memory();
    final r = Report.newDraft(inspector: 'A. Inspector')..location = 'Lab 1';
    final imgId = await store.putImage(Uint8List.fromList([1, 2, 3]));
    r.sections.first.photos.add(ReportPhoto(id: imgId, caption: 'cap'));
    await store.save(r);

    final all = (await store.loadAll()).reports;
    expect(all.single.location, 'Lab 1');
    expect(all.single.inspector, 'A. Inspector');
    expect(all.single.group, defaultGroup);
    expect(all.single.sections.first.photos.single.caption, 'cap');
    expect(await store.getImage(imgId), [1, 2, 3]);

    await store.delete(all.single);
    expect((await store.loadAll()).reports, isEmpty);
    expect(await store.getImage(imgId), isNull);
  });

  test('a corrupt record does not hide the others, and blocks image GC', () async {
    final factory = newIdbFactoryMemory();
    final store = ReportStore(factory);
    final good = Report.newDraft()..location = 'Good';
    final img = await store.putImage(Uint8List.fromList([9]));
    good.sections.first.photos.add(ReportPhoto(id: img));
    await store.save(good);

    // Write a broken record directly.
    final db = await factory.open('inspection_reports');
    final txn = db.transaction('reports', 'readwrite');
    await txn.objectStore('reports').put('{"id": "bad", "date": "not a date"}', 'bad');
    await txn.completed;
    db.close();

    final result = await ReportStore(factory).loadAll();
    expect(result.reports.single.location, 'Good');
    expect(result.unreadable, 1);
    // GC must not run while a record can't be read (its images are unknown).
    final orphan = await store.putImage(Uint8List.fromList([7]));
    expect(await ReportStore(factory).collectGarbage(), 0);
    expect(await store.getImage(orphan), isNotNull);
  });

  test('collectGarbage removes only unreferenced images', () async {
    final store = ReportStore.memory();
    final r = Report.newDraft();
    final kept = await store.putImage(Uint8List.fromList([1]));
    final keptAnnotated = await store.putImage(Uint8List.fromList([2]));
    r.sections.first.photos.add(ReportPhoto(id: kept, annotatedId: keptAnnotated));
    await store.save(r);
    final orphan = await store.putImage(Uint8List.fromList([3]));

    expect(await store.collectGarbage(), 1);
    expect(await store.getImage(orphan), isNull);
    expect(await store.getImage(kept), isNotNull);
    expect(await store.getImage(keptAnnotated), isNotNull);
  });

  test('saveThenDeleteImages saves the report before deleting bytes', () async {
    final store = ReportStore.memory();
    final r = Report.newDraft();
    final img = await store.putImage(Uint8List.fromList([1]));
    r.sections.first.photos.add(ReportPhoto(id: img));
    await store.save(r);

    r.sections.first.photos.clear();
    await store.saveThenDeleteImages(r, [img]);
    expect((await store.load(r.id))!.allPhotos, isEmpty);
    expect(await store.getImage(img), isNull);
  });

  test('inspector profile persists', () async {
    final store = ReportStore.memory();
    expect((await store.loadProfile()).isSet, isFalse);
    expect((await store.loadProfile()).group, defaultGroup);
    await store.saveProfile(const InspectorProfile(name: ' A. Inspector ', group: 'XX-YY'));
    final p = await store.loadProfile();
    expect(p.name, 'A. Inspector');
    expect(p.group, 'XX-YY');
  });
}
