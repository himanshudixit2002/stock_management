import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/services/company_backup.dart';
import 'package:stock_management/services/super_admin_service.dart';

void main() {
  test('a backup has every record, also those without a date', () async {
    final db = FakeFirebaseFirestore();
    final shop = db.collection('companies').doc('c1');
    await shop.set({
      'companyName': 'Asha',
      'createdAt': Timestamp.fromMillisecondsSinceEpoch(1000),
    });
    // The pretend database cannot go on from a document, so this stays below what
    // is read at once.
    for (var i = 0; i < 40; i++) {
      await shop.collection('products').doc('p$i').set({'name': 'P$i'});
    }
    await shop.collection('imports').doc('i1').set({'at': 1});
    await shop.collection('imports').doc('i1').collection('parts').doc('a').set(
      {
        'rows': [1, 2],
      },
    );

    final heard = <int>[];
    final backup = await CompanyBackup.read(
      SuperAdminService(firestore: db),
      const CompanyModel(id: 'c1', companyName: 'Asha'),
      onProgress: heard.add,
    );
    final read =
        jsonDecode(utf8.decode(CompanyBackup.bytes(backup)))
            as Map<String, dynamic>;
    expect((read['company'] as Map)['companyName'], 'Asha');
    final records = read['records'] as Map;
    expect(records.keys, unorderedEquals(['products', 'imports']));
    expect(records['products'], hasLength(40));
    expect(((records['imports'] as List).single as Map)['parts'], [
      {
        'id': 'a',
        'rows': [1, 2],
      },
    ]);
    expect(heard.last, 41);
  });

  test('the keys of its helpers are not in it', () async {
    final db = FakeFirebaseFirestore();
    final shop = db.collection('companies').doc('c1');
    await shop.set({'companyName': 'Asha'});
    await shop.collection('products').doc('p1').set({'name': 'Soap'});
    await shop.collection('keys').doc('k1').set({
      'digits': '471902',
      'givenAt': Timestamp.now(),
    });
    final service = SuperAdminService(firestore: db);
    final backup = await CompanyBackup.read(
      service,
      const CompanyModel(id: 'c1', companyName: 'Asha'),
    );
    final file = utf8.decode(CompanyBackup.bytes(backup));
    expect(file, contains('Soap'));
    expect(file, isNot(contains('471902')));
    // And the console does not list them among the records.
    expect(await service.collectionCounts('c1'), isNot(contains('keys')));
    expect(
      SuperAdminService.shownCollections.length,
      SuperAdminService.companyCollections.length - 1,
    );
  });

  test('the file is called like the company, whatever its name', () {
    final day = DateTime(2026, 12, 26);
    String name(String company) => CompanyBackup.fileName(
      CompanyModel(id: 'c1', companyName: company),
      day,
    );
    expect(name('Asha Stores'), 'Asha Stores 2026-12-26.json');
    expect(name('A/B: "C" <d>'), 'A B C d 2026-12-26.json');
  });
}
