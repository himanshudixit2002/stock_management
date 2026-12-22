import '../config/shop_type_presets.dart';
import '../models/workspace_setup_plan.dart';
import '../utils/gst_helpers.dart';

/// Reads an owner's description of their business without the assistant.
///
/// Setup must finish on a weak signal, or while the assistant is down, so this
/// does a plainer version of the same job from the words used: English,
/// Hinglish, and the common Hindi ones. It only claims what a word supports,
/// and leaves the rest as questions.
WorkspaceSetupPlan readBusinessDescription(
  String description, {
  String businessName = '',
}) {
  final text = ' ${description.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')} '
      // Taking cards is not selling on credit.
      .replaceAll('credit card', 'card');
  final preset = _businessTypeIn(text);

  final needs = {...preset.needs};
  final refused = <String>{};
  for (final entry in _needWords.entries) {
    switch (_mentioned(text, entry.value)) {
      case _Mention.yes:
        needs.add(entry.key);
      case _Mention.no:
        refused.add(entry.key);
      case _Mention.none:
        break;
    }
  }
  final details = _detailsIn(description, businessName);
  if (details.gstin.isNotEmpty) needs.add('gst');

  final places = _placesIn(text);
  if (places.length > 1) needs.add('locations');

  var plan = WorkspaceSetupPlan.fromPreset(
    preset,
    source: SetupSource.words,
    details: details,
    needs: needs,
    ask: [
      for (final id in preset.ask)
        if (!refused.contains(id)) id,
    ],
    locations: places,
  );
  for (final id in refused) {
    plan = plan.withNeed(id, false);
  }
  return plan;
}

enum _Mention { none, yes, no }

/// Words that say a business does something. Matched as whole words.
const Map<String, List<String>> _needWords = {
  'counter': ['counter', 'walk in', 'walk-in', 'pos'],
  'credit': [
    'credit',
    'udhaar',
    'udhar',
    'khata',
    'pay later',
    'baaki',
    'उधार',
    'खाता',
  ],
  'gst': ['gst', 'gstin', 'जीएसटी'],
  'quotes': ['quotation', 'quotations', 'quote', 'quotes', 'estimate'],
  'orders': [
    'deliver',
    'delivery',
    'deliveries',
    'home delivery',
    'dispatch',
    'take orders',
    'डिलीवरी',
  ],
  'price_lists': ['special price', 'special prices', 'different prices'],
  'recurring': ['every month', 'monthly bill', 'monthly bills', 'subscription'],
  'till_shifts': ['cashier', 'cashiers', 'shifts'],
  'suppliers': ['supplier', 'suppliers', 'purchase order', 'purchase orders'],
  'barcode': ['barcode', 'barcodes', 'scanner'],
  'expiry': ['expiry', 'expire', 'expires', 'batch', 'batches'],
  'variants': ['sizes', 'colours', 'colors', 'size and colour'],
  'serials': ['serial', 'serial number', 'serial numbers', 'imei', 'warranty'],
  'locations': [
    'branches',
    'godown',
    'godowns',
    'warehouses',
    'multiple shops',
    'गोदाम',
  ],
  'wastage': ['damage', 'damaged', 'breakage', 'spoil', 'spoilage', 'wastage'],
  'counting': ['stock count', 'stock counting', 'physical count', 'stock take'],
  'reserve': ['keep aside', 'reserve', 'advance booking', 'layaway'],
  'approvals': ['approval', 'approvals', 'requisition'],
  'repairs': ['repair', 'repairs', 'repairing', 'servicing', 'मरम्मत'],
  'manufacturing': [
    'manufacture',
    'we make',
    'i make',
    'raw material',
    'raw materials',
    'production',
  ],
  'job_work': ['job work', 'jobwork', 'job-work'],
  'profit': ['profit', 'margin', 'munafa', 'मुनाफा'],
  'expenses': ['expense', 'expenses', 'salary', 'salaries', 'kharcha', 'खर्चा'],
  'planning': ['forecast', 'forecasts', 'budget', 'budgets'],
  'commission': ['commission', 'commissions'],
};

final RegExp _refusalBefore = RegExp(
  r"(?:\b(?:no|not|dont|don't|don’t|never|without|nahi|nahin)\b|नहीं)(?:\s+\S+){0,3}\s*$",
);
final RegExp _refusalAfter = RegExp(
  r'^\s*(?:\S+\s+){0,2}(?:nahi|nahin|nai|नहीं)(?=\s|$)',
);
final RegExp _clauseBreak = RegExp(r'[.,;!?\n]| but | lekin ');

/// Where [word] occurs in [text] as a whole word.
///
/// Not `\b`: that only knows Latin letters, so it never matches Hindi.
Iterable<int> _positions(String text, String word) sync* {
  bool isLetter(String ch) =>
      RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true).hasMatch(ch);
  var from = 0;
  while (true) {
    final at = text.indexOf(word, from);
    if (at < 0) return;
    final end = at + word.length;
    if ((at == 0 || !isLetter(text[at - 1])) &&
        (end >= text.length || !isLetter(text[end]))) {
      yield at;
    }
    from = at + 1;
  }
}

/// A plain mention wins over a refused one: "no credit at the counter, but
/// credit for schools" means they do give credit.
_Mention _mentioned(String text, List<String> words) {
  var result = _Mention.none;
  for (final word in words) {
    for (final at in _positions(text, word)) {
      final before = text.substring(0, at).split(_clauseBreak).last;
      final after = text.substring(at + word.length).split(_clauseBreak).first;
      final refused =
          _refusalBefore.hasMatch(before) || _refusalAfter.hasMatch(after);
      if (!refused) return _Mention.yes;
      result = _Mention.no;
    }
  }
  return result;
}

ShopTypePreset _businessTypeIn(String text) {
  ShopTypePreset? best;
  var bestScore = 0;
  for (final preset in kShopTypePresets) {
    var score = 0;
    for (final word in preset.keywords) {
      if (_mentioned(text, [word]) != _Mention.yes) continue;
      // "shop" and "store" fit anyone, so any other word beats them.
      score += preset.type == ShopType.generalRetail ? 1 : 10 + word.length;
    }
    if (score > bestScore) {
      best = preset;
      bestScore = score;
    }
  }
  return best ?? shopTypePresetById('other')!;
}

final RegExp _gstin = RegExp(
  r'\b\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]\b',
  caseSensitive: false,
);
final RegExp _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]*\w');
final RegExp _upi = RegExp(r'(?<![\w.])[\w.-]{2,}@[a-zA-Z]{2,}(?![\w.]*\.\w)');
final RegExp _phone = RegExp(
  r'(?<!\d)(?:\+?91[\s-]?)?([6-9]\d{4}[\s-]?\d{5})(?!\d)',
);
final RegExp _named = RegExp(
  r"(?:\bcalled|\bnamed|\bname is|\bnaam hai|\bnaam)\s+"
  r"([\p{L}\p{N}][\p{L}\p{M}\p{N}&'’.-]*(?:\s+[\p{L}\p{N}&][\p{L}\p{M}\p{N}&'’.-]*){0,3}?)"
  r"(?=\s+(?:in|at|near|and|with|we|i|hai|from)\b|[,;\n]|\.\s|\.?$)",
  caseSensitive: false,
  unicode: true,
);

SetupDetails _detailsIn(String description, String businessName) {
  final gstin = _gstin.firstMatch(description)?.group(0)?.toUpperCase() ?? '';
  final email = _email.firstMatch(description)?.group(0) ?? '';
  final withoutEmail = email.isEmpty
      ? description
      : description.replaceAll(email, ' ');
  // A name at the end of a sentence comes with its full stop.
  final named = (_named.firstMatch(description)?.group(1) ?? '').replaceFirst(
    RegExp(r'[.\s]+$'),
    '',
  );
  return SetupDetails(
    businessName: businessName.trim().isEmpty ? named : businessName.trim(),
    phone:
        _phone
            .firstMatch(description)
            ?.group(1)
            ?.replaceAll(RegExp(r'\D'), '') ??
        '',
    email: email,
    gstin: GstHelpers.isValidGstin(gstin) ? gstin : '',
    upiId: _upi.firstMatch(withoutEmail)?.group(0) ?? '',
  ).withStateFromGstin();
}

final RegExp _placeCount = RegExp(
  r'\b(two|three|four|five|do|teen|char|[2-8])\s+'
  r'(shops|stores|branches|godowns|warehouses|dukaan|dukan)\b',
);

/// "3 shops" as three places to keep stock, ready to be renamed.
List<String> _placesIn(String text) {
  final match = _placeCount.firstMatch(text);
  if (match == null) return const [];
  const words = {
    'two': 2,
    'do': 2,
    'three': 3,
    'teen': 3,
    'four': 4,
    'char': 4,
    'five': 5,
  };
  final count = words[match.group(1)] ?? int.parse(match.group(1)!);
  final name = switch (match.group(2)) {
    'godowns' => 'Godown',
    'warehouses' => 'Warehouse',
    'branches' => 'Branch',
    _ => 'Shop',
  };
  return [for (var i = 1; i <= count; i++) '$name $i'];
}
