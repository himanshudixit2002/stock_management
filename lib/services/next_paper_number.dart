import 'package:cloud_firestore/cloud_firestore.dart';

/// The number of the next order or return in [papers].
///
/// One more than the highest there is. Old papers have none, so in a shop from
/// before the numbers they are counted: whoever has 7 orders goes on with 8.
///
/// Ask in a transaction, after it has read the shop's own record: that counts every
/// new order. When somebody else was quicker it starts again, and then this sees
/// theirs. Returns are not counted there, so two that are made in the same second can
/// get one number. Both are kept.
///
/// Null when nobody can say, without internet for one: the paper is saved all the
/// same and keeps its letters. This device alone would count from what it saw last,
/// and another one may be further.
Future<int?> nextPaperNumber(
  CollectionReference<Map<String, dynamic>> papers,
) async {
  const wait = Duration(seconds: 4);
  try {
    final last = await papers
        .orderBy('number', descending: true)
        .limit(1)
        .get(const GetOptions(source: Source.server))
        .timeout(wait);
    if (last.docs.firstOrNull?.data()['number'] case final num highest) {
      return highest.toInt() + 1;
    }
    return ((await papers.count().get().timeout(wait)).count ?? 0) + 1;
  } on Object {
    return null;
  }
}
