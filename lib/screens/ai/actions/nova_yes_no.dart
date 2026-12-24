/// Yes and no, the way people say them. Mirrors `pending.py`, for cards the
/// app settles by itself.
///
/// Every word has to belong: "tees kar do" ends like a yes and means "make it
/// thirty".
library;

const _yes = {
  'yes', 'yeah', 'yep', 'yup', 'ya', 'ok', 'okay', 'sure', 'confirm', 'done', //
  'correct', 'right', 'perfect', 'haan', 'han', 'ha', 'haa', 'hanji', 'haanji',
  'ji', 'theek', 'thik', 'sahi', 'bilkul', 'pakka', 'zaroor', 'chalega', 'karo',
  'kardo', 'kariye', 'kijiye', 'accha', 'acha', 'achha',
  'हाँ', 'हां', 'हा', 'जी', 'ठीक', 'सही', 'बिल्कुल', 'बिलकुल', 'पक्का', 'करो',
  'ओके', 'यस', 'चलेगा', 'अच्छा', 'डन', 'कन्फर्म',
};
const _along = {
  'it',
  'that',
  'this',
  'do',
  'de',
  'dena',
  'dijiye',
  'kar',
  'please',
  'bhai', //
  'boss', 'hai', 'na', 'naa', 'sir', 'madam', 'yaar', 'nova', 'ab', 'abhi',
  'jaldi',
  'ekdum',
  'yeh',
  'ye',
  'यह',
  'ये',
  'to',
  'toh',
  'go',
  'ahead',
  'thanks',
  'ho',
  'jaye',
  'so',
  'दो',
  'है',
  'कर',
  'दे',
  'देना',
  'भाई',
  'ना',
  'अब',
  'अभी',
  'दीजिए',
  'प्लीज',
  'जल्दी',
};
const _no = {
  'no', 'nope', 'nahi', 'nahin', 'nhi', 'nai', 'cancel', 'stop', 'dont', //
  'mat', 'rehne', 'chhodo', 'chodo', 'band', 'ruko', 'ruk', 'galat', 'wrong',
  'नहीं', 'नही', 'मत', 'रहने', 'छोड़ो', 'रुको', 'कैंसल', 'कैंसिल', 'गलत', 'नो',
};
const _alongNo = {
  'chahiye', 'arre', 'sorry', 'wait', 'karna', 'thanks', 'thank', 'you', //
  'चाहिए', 'अरे', 'करना',
};

List<String> _words(String said) => said
    .toLowerCase()
    .replaceAll(RegExp(r"['’]"), '')
    .split(RegExp(r'[\s.,!?;:।]+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// "Na ji" is a polite no. Behind a verb the same word only asks nicely: "kar do
/// na" is a yes.
bool _startsWithNa(List<String> words) =>
    const {'na', 'naa', 'ना'}.contains(words.firstOrNull);

bool novaSaidNo(String said) {
  final words = _words(said);
  return words.isNotEmpty &&
      words.length <= 7 &&
      (words.any(_no.contains) || _startsWithNa(words)) &&
      words.every(
        (w) =>
            _no.contains(w) ||
            _along.contains(w) ||
            _alongNo.contains(w) ||
            _yes.contains(w),
      );
}

bool novaSaidYes(String said) {
  final words = _words(said);
  if (words.isEmpty ||
      words.length > 7 ||
      words.any(_no.contains) ||
      _startsWithNa(words)) {
    return false;
  }
  final yes =
      words.any(_yes.contains) ||
      RegExp(
        r'(^| )(kar do|do it|go ahead|कर दो)( |$)',
      ).hasMatch(words.join(' '));
  return yes && words.every((w) => _yes.contains(w) || _along.contains(w));
}
