import '../models/customer_model.dart';

/// The last ten figures of a number, which are the same however it was written:
/// with +91, with a nought before it, or with spaces. Empty when there are fewer.
String lastTen(String phone) {
  final figures = phone.replaceAll(RegExp(r'\D'), '');
  return figures.length < 10 ? '' : figures.substring(figures.length - 10);
}

/// A number as it is kept: `98765 43210` and `+91 98765-43210` are one number. One
/// from abroad keeps its country.
String cleanPhone(String typed) {
  final text = typed.trim();
  final figures = text.replaceAll(RegExp(r'\D'), '');
  if (figures.length == 10) return figures;
  if (figures.length == 11 && figures.startsWith('0')) {
    return figures.substring(1);
  }
  if (figures.length == 12 && figures.startsWith('91')) {
    return figures.substring(2);
  }
  return text.startsWith('+') ? '+$figures' : figures;
}

String _plain(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[.,]'), ' ')
    .replaceAll(RegExp(r'\s+(ji|bhai|bhaiya|sir|madam|didi|saab|sahab)$'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Whoever is here already with this number, or with this name when no number
/// says otherwise. The same person under a second record is how a debt gets split
/// and missed.
CustomerModel? sameCustomer(
  Iterable<CustomerModel> all, {
  required String name,
  required String phone,
  String exceptId = '',
}) {
  final number = lastTen(phone);
  final wanted = _plain(name);
  CustomerModel? byName;
  for (final c in all) {
    if (c.id == exceptId) continue;
    final theirs = lastTen(c.phone);
    if (number.isNotEmpty && theirs == number) return c;
    if (byName == null &&
        wanted.length >= 3 &&
        _plain(c.name) == wanted &&
        // Another number, another person.
        (number.isEmpty || theirs.isEmpty)) {
      byName = c;
    }
  }
  return byName;
}
