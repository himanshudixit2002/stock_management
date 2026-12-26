import '../models/audit_log_model.dart';
import '../models/service_job_model.dart';
import '../services/change_book.dart' show ChangeKind;
import 'currency.dart';
import 'khata_words.dart' show wayName;
import 'product_words.dart';

/// What an entry of "Who did what" says, as a person would tell it.
///
/// The owner read "Variance -20" and "Sales order id nDLvBBGBlY2mNzV4Utra". An
/// entry is stored as a word for the action and some values, and this puts them
/// into one sentence: "Counted ₹20 less than there should be".
class AuditWords {
  const AuditWords(this.did, [this.more = const []]);

  /// Without a full stop, so that " by Ravi" can follow it.
  final String did;

  /// What did not go into the sentence, for whoever wants to know all of it.
  final List<(String, String)> more;
}

final _newWord = RegExp('([a-z])([A-Z])');

/// `counter_sale` is "Counter sale" and `quantityChange` "Quantity change".
String plainWordsOf(String stored) {
  final words = stored
      .replaceAllMapped(_newWord, (m) => '${m[1]} ${m[2]}')
      .replaceAll('_', ' ')
      .trim()
      .toLowerCase();
  if (words.isEmpty) return '';
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

/// The word for what an entry is about.
String auditKindName(String stored) => switch (stored.toLowerCase()) {
  'invoice' => 'Bill',
  'vendor' => 'Supplier',
  'bom' => 'Recipe',
  'assistant' => 'Nova',
  'transferorder' => 'Parcel',
  'stockhold' => 'Kept aside',
  'landedcost' => 'Freight',
  'registersession' => 'Shift',
  'servicejob' => 'Repair',
  'jobworkorder' => 'Job work',
  _ => plainWordsOf(stored),
};

/// A change to many products, written by the `ChangeBook`.
bool isAuditOfMany(AuditLogModel log) =>
    log.changes.containsKey('kind') && log.changes.containsKey('count');

/// What an entry is called. "Buying prices up 4%" is not for everybody.
String auditName(AuditLogModel log, {required bool costs}) =>
    !costs && isAuditOfMany(log) && log.changes['kind'] == ChangeKind.costs
    ? 'Buying prices'
    : log.entityName;

/// The sentence for [log]. Without [costs] nothing is told about what the shop
/// pays for its goods.
AuditWords auditWords(
  AuditLogModel log, {
  required String symbol,
  required bool costs,
}) {
  final all = _Changes(log.changes, symbol);
  final did = _sentence(log, all, costs);
  // Something an older app wrote, or a newer one.
  if (did == null) {
    return AuditWords(plainWordsOf(log.action), all.rest(costs: costs));
  }
  return AuditWords(
    did,
    isAuditOfMany(log) ? const [] : all.rest(costs: costs),
  );
}

String? _sentence(AuditLogModel log, _Changes c, bool costs) {
  // "Kept 3 pcs." and then why, in the words of whoever did it.
  String why(String said, [String key = 'reason']) {
    final reason = c.words(key);
    return reason.isEmpty ? said : '$said: $reason';
  }

  String at(String key, [String word = 'at']) {
    final place = c.words(key);
    return place.isEmpty ? '' : ' $word $place';
  }

  switch (log.action) {
    case 'delete_product':
      return 'Deleted';
    case 'edit_product':
      final parts = [
        for (final MapEntry(:key, :value) in log.changes.entries)
          if ('${value ?? ''}'.trim().isNotEmpty && (costs || key != costWords))
            '${isFieldWords(key) ? key : plainWordsOf(key)} $value',
      ];
      c.told(log.changes.keys);
      return parts.isEmpty ? 'Changed' : parts.join(', ');
    case _ when isAuditOfMany(log):
      return switch (log.changes['count']) {
        1 => '1 product changed',
        final n => '$n products changed',
      };

    // --- Goods ---------------------------------------------------------------
    case 'stock_in':
      final from = c.words('vendorName');
      return why(
        '${c.pcs('quantityChange')} came in${at('location')}'
        '${from.isEmpty ? '' : ', from $from'}',
      );
    case 'stock_out':
      c.told(const ['vendorName']);
      return why('Took ${c.pcs('quantityChange')} out${at('location', 'of')}');
    case 'damage':
      return why('${c.pcs('quantityChange')} damaged${at('location')}');
    case 'adjustment':
      final by = c.number('adjustmentDelta');
      final many = c.pcs('adjustmentDelta');
      return why(
        by == 0
            ? 'Counted${at('location')}, and it was right'
            : 'Counted $many ${by > 0 ? 'more' : 'less'}${at('location')}',
      );
    case 'assembly_build' || 'assembly_unbuild':
      c.told(const ['runs', 'components']);
      final many = c.pcs('outputUnits');
      return log.action == 'assembly_build'
          ? 'Made $many${at('location')}'
          : 'Took $many apart again${at('location')}';
    case 'unit_conversion':
      c.told(const ['conversion', 'relatedRecords']);
      return 'Counted in another way: ${c.words('from')} is now '
          '${c.words('to')}';
    case 'unit_conversions_applied':
      return 'Changed the pack of ${c.things('packsChanged')}, and counted '
          '${c.things('stockConverted')} in another way';
    case 'unit_conversion_added' ||
        'unit_conversion_updated' ||
        'unit_conversion_deleted':
      final rule = c.words('conversion');
      final where = c.words('scope');
      return '${log.action.endsWith('deleted')
          ? 'Taken away'
          : log.action.endsWith('added')
          ? 'New'
          : 'Changed'}: $rule${where.isEmpty ? '' : ', for $where'}';

    // --- What came from a supplier, and went back ------------------------------
    case 'goods_came_in':
      return '${c.pcs('pieces')} of ${c.things('things')} came in'
          '${c.also('broken', 'broken')}${c.also('missing', 'missing')}'
          '${costs ? c.money('total', ', bill of ') : c.hidden('total')}';
    case 'prices_written':
      c.told(const ['pieces', 'broken', 'missing']);
      return 'Wrote the prices of ${c.things('things')}'
          '${costs ? c.money('total', ', bill of ') : c.hidden('total')}';
    case 'goods_taken_back':
      c.told(const ['soldAlready', 'things']);
      return 'Took this delivery out again, ${c.pcs('pieces')}';
    case 'supplier_took_back' || 'supplier_gave':
      c.told(const ['returnId']);
      final many = c.pcs('pieces');
      final amount = costs
          ? c.money('amount', ' ', none: ' something')
          : '${c.hidden('amount')} something';
      final gave = switch (c.words('gave')) {
        'less' => 'they take$amount off what you owe',
        'money' => 'they gave$amount back',
        'goods' => 'they gave new ones',
        'nothing' => 'they gave nothing for it',
        _ => '',
      };
      if (log.action == 'supplier_gave') {
        return gave.isEmpty
            ? 'Said what they give for $many'
            : 'For $many $gave';
      }
      return 'Took $many back${gave.isEmpty ? '' : ', $gave'}';
    case 'supplier_took_back_undone':
      c.told(const ['returnId', 'gave', 'amount']);
      return 'They did not take ${c.pcs('pieces')} back after all';

    // --- From one place to another -------------------------------------------
    case 'transfer' || 'transfer_dispatch' || 'transfer_receive':
      c.told(const ['parcel']);
      final many = '${c.pcs('units')} of ${c.things('lines')}';
      return switch (log.action) {
        'transfer' => 'Moved $many',
        'transfer_dispatch' => 'Sent $many',
        _ =>
          '$many arrived${c.also('back', 'went back')}'
              '${c.also('broken', 'broken')}${c.also('lost', 'lost')}',
      };
    case 'transfer_cancel':
      c.told(const ['parcel', 'lines']);
      return 'Called this parcel off, ${c.pcs('units')}';
    case 'rename_place':
      return 'Was called ${c.words('was')} before';
    case 'close_place':
      return 'Closed. The goods went to ${c.words('to')}';
    case 'open_place':
      final from = c.words('from');
      return from.isEmpty
          ? 'Opened again'
          : 'Opened again. The goods came back from $from';

    // --- Kept for somebody ------------------------------------------------------
    case 'slip_tied':
      return 'Kept ${c.pcs('units')} aside for them';
    case 'slip_tied_again':
      return 'Kept ${c.pcs('units')} aside for them again';
    case 'slip_put_back':
      return 'Put ${c.pcs('units')} back on the shelf';
    case 'slip_handed_over':
      return 'They took ${c.pcs('units')} along';
    case 'slip_sold_to_other':
      return 'Sold ${c.pcs('units')} of ${c.words('product')} to somebody else, '
          'on bill ${c.words('bill')}';

    // --- Bills ------------------------------------------------------------------
    case 'counter_sale' || 'bill_made':
      c.told(const ['number', 'soldBy']);
      return '${log.action == 'counter_sale' ? 'Sold' : 'Made a bill of'} '
          '${c.things('items')}${c.money('total', ' for ')}';
    case 'counter_refund':
      c.told(const ['number', 'total', 'restocked']);
      final how = c.words('method');
      final back = c.money('moneyBack', '', none: 'no money');
      return why(
        how == 'kept'
            ? 'Goods came back, $back is kept for their next bill'
            : 'Goods came back, $back given back'
                  '${how.isEmpty
                      ? ''
                      : how == 'cash'
                      ? ' in cash'
                      : ' by ${wayName(how)}'}',
      );
    case 'supplier_bill' || 'bill_cancelled':
      c.told(const ['products']);
      final whose = c.words('party');
      final from = log.action == 'supplier_bill';
      final sum = from && !costs ? c.hidden('total') : c.money('total', ' of ');
      return '${from ? 'Wrote down a bill' : 'Cancelled the bill'}$sum'
          '${whose.isEmpty ? '' : ' ${from ? 'from' : 'for'} $whose'}';
    case 'payment_way_changed':
      return 'Changed how${c.money('amount', ' ')} was paid: '
          '${wayName(c.words('before'))} → ${wayName(c.words('after'))}';

    // --- Money ------------------------------------------------------------------
    case 'money_taken':
      c.told(const ['receiptId']);
      final left = c.number('left');
      final side = log.entityType == 'Customer';
      return [
        '${side ? 'Gave you' : 'Got'}${c.money('amount', ' ')}',
        if (c.number('letGo') > 0) '${c.money('letGo', '')} was let go',
        left > 0
            ? '${c.money('left', '')} is left to pay'
            : left < 0
            ? '${c.money('left', '')} lies here for next time'
            : 'all paid now',
      ].join(', ');
    case 'money_taken_back':
      c.told(const ['receiptId']);
      return why('Took${c.money('amount', ' ')} out again', 'why');
    case 'cheque_bounced':
      c.told(const ['receiptId']);
      return why('The cheque of${c.money('amount', ' ')} did not pass', 'why');
    case 'money_given_back':
      c.told(const ['receiptId']);
      return 'Got${c.money('amount', ' ')} back';
    case 'old_balance_set':
      return 'Changed the old balance from ${c.money('from', '', none: 'nothing')} '
          'to ${c.money('to', '', none: 'nothing')}';
    case 'register_session_closed':
      c.told(const ['expected']);
      final off = c.number('variance');
      final counted = c.money('counted', '', none: 'an empty drawer');
      final many = c.words('invoices');
      return '${off == 0 ? 'Counted $counted, exactly as it should be' : 'Counted ${c.money('variance', '')} '
                    '${off < 0 ? 'less' : 'more'} than there should be'}'
          '${many.isEmpty || many == '0' ? c.hidden('sales') : ', after $many '
                    '${many == '1' ? 'bill' : 'bills'}${c.money('sales', ' of ')}'}';

    // --- Orders, quotations, requests ---------------------------------------------
    case 'quotation_accepted' || 'quotation_declined':
      c.told(const ['lines']);
      return why(
        '${log.action.endsWith('accepted') ? 'They said yes' : 'They said no'}'
            '${c.money('value', ' to ')}',
        'note',
      );
    case 'quotation_converted':
      c.told(const ['salesOrderId', 'lines']);
      return 'Made an order of it${c.money('value', ', ')}';
    case 'shipment_dispatched':
      c.told(const ['salesOrderId']);
      return 'Sent ${c.pcs('units')}${at('carrier', 'with')}';
    case 'requisition_approved' || 'requisition_rejected':
      return why(
        '${log.action.endsWith('approved') ? 'Said yes' : 'Said no'} to '
            '${c.things('lines')}'
            '${costs ? c.money('estimatedTotal', ', about ') : c.hidden('estimatedTotal')}',
        'note',
      );
    case 'requisition_converted':
      c.told(const ['purchaseOrderId']);
      return 'Put ${c.things('lines')} on the list to buy'
          '${costs ? c.money('totalAmount', ', about ') : c.hidden('totalAmount')}';
    case 'landed_cost_applied' || 'landed_cost_reversed':
      final sum = costs ? c.money('charges', ' ') : c.hidden('charges');
      c.told(const ['upliftPercent']);
      return log.action.endsWith('applied')
          ? 'Put$sum of freight on the cost of ${c.things('lines')}'
          : 'Took$sum of freight off the cost of ${c.things('lines')} again';

    // --- Repairs, and work outside ---------------------------------------------
    case 'service_parts_issued':
      c.told(const ['parts']);
      return 'Took ${c.pcs('units')} of parts${at('location', 'from')}';
    case _ when log.action.startsWith('service_job_'):
      c.told(const ['from', 'to', 'billable']);
      final now = ServiceJobModel.statusLabelOf(
        ServiceJobModel.statusFromString(
          log.action.substring('service_job_'.length),
        ),
      );
      return 'This job is now: $now';
    case 'job_work_issued':
      c.told(const ['components']);
      return 'Gave ${c.pcs('units')}${at('vendor', 'to')}${at('from', 'from')}';
    case 'job_work_received':
      if (!costs) c.told(const ['unitCost']);
      c.told(const ['costWritten']);
      return 'Got ${c.pcs('units')} back${at('location')}';
    case 'job_work_closed':
      c.told(const ['returnedComponents', 'receivedUnits']);
      final left = c.number('returnedUnits');
      return left > 0
          ? 'Finished. ${c.pcs('returnedUnits')} came back unused'
          : 'Finished';

    // --- People -------------------------------------------------------------------
    case 'key_added':
      final job = c.words('job');
      return job.isEmpty ? 'Got a key' : 'Got a key as $job';
    case 'digits_updated':
      return 'Got new digits for the key';
    case 'person_joined':
      return 'Joined the shop';
    case 'role_deleted':
      final people = c.words('people');
      return people.isEmpty ? 'Deleted' : 'Deleted. It was the job of $people';
    case 'role_updated' || 'rights_updated':
      final job = c.words('role');
      final rights = c.rights();
      return [
        if (job.isNotEmpty) 'Works as $job now',
        ...rights,
        if (job.isEmpty && rights.isEmpty) 'Changed',
      ].join('. ');

    // --- Lists --------------------------------------------------------------------
    case 'list_brought':
      return 'Brought a list in: ${c.count('new')} new, ${c.count('known')} '
          'you had already';
    case 'list_taken':
      c.told(const ['file']);
      return 'Took a list out, ${c.count('lines')} lines';
    case 'list_taken_back':
      final out = c.number('out');
      return 'Took this list back: '
          '${out > 0 ? '${c.count('out')} are gone, ' : ''}'
          '${c.count('asBefore')} are as before';

    case _ when log.action.startsWith('nova_'):
      return 'Nova did it, after a yes';
  }
  return null;
}

/// The values of an entry, and which of them the sentence has told already.
class _Changes {
  _Changes(this._all, this.symbol);

  final Map<String, dynamic> _all;
  final String symbol;
  final _told = <String>{};

  /// The address of a paper in the database says nothing to anybody.
  static final _address = RegExp(r'^(?=.*\d)[A-Za-z0-9_-]{18,}$');

  void told(Iterable<String> keys) => _told.addAll(keys);

  String hidden(String key) {
    _told.add(key);
    return '';
  }

  String words(String key) {
    _told.add(key);
    return '${_all[key] ?? ''}'.trim();
  }

  double number(String key) {
    _told.add(key);
    return switch (_all[key]) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s) ?? 0,
      _ => 0,
    };
  }

  /// `1,240`, whatever sign it was stored with.
  String count(String key) => _whole(number(key).abs().round());

  String _whole(int many) => Money.number(many, symbol: symbol, decimals: 0);

  String pcs(String key) => '${count(key)} pcs';

  String things(String key) {
    final many = number(key).abs().round();
    return '${_whole(many)} ${many == 1 ? 'thing' : 'things'}';
  }

  /// ", 2 broken", or nothing when there are none.
  String also(String key, String word) =>
      number(key) > 0 ? ', ${count(key)} $word' : hidden(key);

  /// [before] and the amount without a sign, or [none] when it is nothing.
  String money(String key, String before, {String none = ''}) {
    final amount = number(key).abs();
    return amount < .005 ? none : '$before${Money.short(symbol, amount)}';
  }

  /// What somebody may do now, and what no more.
  List<String> rights() => [
    if (words('allowed') case final may when may.isNotEmpty) 'May now: $may',
    if (words('stopped') case final not when not.isNotEmpty)
      'May not any more: $not',
  ];

  /// What the sentence did not say.
  List<(String, String)> rest({required bool costs}) => [
    for (final MapEntry(:key, :value) in _all.entries)
      if (!_told.contains(key) &&
          '${value ?? ''}'.trim().isNotEmpty &&
          !_address.hasMatch('$value') &&
          (costs || key != costWords))
        (
          isFieldWords(key) ? key : plainWordsOf(key),
          switch (value) {
            true => 'Yes',
            false => 'No',
            final num n => valueWords(n),
            _ => '$value',
          },
        ),
  ];
}
