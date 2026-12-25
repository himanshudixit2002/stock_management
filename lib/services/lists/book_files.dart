/// People with what they owe, and the bills of a month, as sheets of a file.
library;

import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/vendor_model.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/invoice_tax_split.dart';
import '../../utils/khata.dart';
import '../gst_export_service.dart';
import 'list_words.dart' show asItWas;
import 'xlsx_writer.dart';

/// Headings of the people that say who owes whom. By them the app knows its own
/// file again: what stands there is worked out from bills and the khata, so it
/// must not come back as an old balance on top of them.
const String theyOweHeading = 'They owe you';
const String youOweHeading = 'You owe them';

/// Somebody the shop sells to or buys from, as a row of a file.
class PersonOut {
  const PersonOut({
    this.id = '',
    required this.name,
    this.phone = '',
    this.address = '',
    this.email = '',
    this.gstin = '',
    this.note = '',
    this.owed,
  });

  PersonOut.customer(CustomerModel c, [Owed? owed])
    : this(
        id: c.id,
        name: c.name,
        phone: c.phone,
        address: c.address,
        email: c.email,
        gstin: c.gstin,
        note: c.notes,
        owed: owed,
      );

  PersonOut.supplier(VendorModel v, [Owed? owed])
    : this(
        id: v.id,
        name: v.name,
        phone: v.phone,
        address: v.address,
        email: v.email,
        gstin: v.gstin,
        note: v.notes,
        owed: owed,
      );

  /// Empty for a name that only stands on bills.
  final String id;
  final String name;
  final String phone;
  final String address;
  final String email;
  final String gstin;
  final String note;
  final Owed? owed;
}

/// Everybody of one side: those of the shop, and names that only stand on bills
/// with something left to pay. Who is hidden comes along only while money is
/// open, so the sum is the one of the page "Who owes".
List<PersonOut> peopleToTake({
  required bool suppliers,
  List<CustomerModel> customers = const [],
  List<VendorModel> vendors = const [],
  OweBook? book,
}) {
  // Only those with something open.
  final owed = {for (final o in book?.people ?? const <Owed>[]) o.partyId: o};
  final known = suppliers
      ? [
          for (final v in vendors)
            if (v.isActive || owed.containsKey(v.id))
              PersonOut.supplier(v, owed[v.id]),
        ]
      : [
          for (final c in customers)
            if (c.isActive || owed.containsKey(c.id))
              PersonOut.customer(c, owed[c.id]),
        ];
  known.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final ids = {for (final v in vendors) v.id, for (final c in customers) c.id};
  return [
    ...known,
    for (final MapEntry(key: id, value: o) in owed.entries)
      if (!ids.contains(id)) PersonOut(name: o.name, phone: o.phone, owed: o),
  ];
}

/// The people, and a copy of how they were. [withOpen]: with what is left to pay.
List<OutSheet> peopleFile(
  List<PersonOut> people, {
  required bool suppliers,
  required bool withOpen,
}) {
  final name = suppliers ? 'Suppliers' : 'Customers';
  double sum(PersonOut p, {required bool theyOwe}) {
    final total = p.owed?.total ?? 0;
    final theirs = total > 0 != suppliers;
    return theirs == theyOwe ? (total.abs() * 100).round() / 100 : 0;
  }

  Object? amount(PersonOut p, {required bool theyOwe}) {
    final value = sum(p, theyOwe: theyOwe);
    return value == 0 ? null : value;
  }

  final they = OutColumn<PersonOut>(
    theyOweHeading,
    (p) => amount(p, theyOwe: true),
    look: OutLook.money,
  );
  final you = OutColumn<PersonOut>(
    youOweHeading,
    (p) => amount(p, theyOwe: false),
    look: OutLook.money,
  );
  OutSheet sheet(String name, {bool hidden = false}) => OutSheet.of<PersonOut>(
    name,
    [
      OutColumn('Name', (p) => p.name, width: 30),
      OutColumn('Phone', (p) => p.phone, width: 16),
      if (withOpen) ...[
        if (suppliers) ...[you, they] else ...[they, you],
        OutColumn('Open since', (p) => _dayOf(p.owed?.since), width: 12),
      ],
      OutColumn('Address', (p) => p.address, width: 32),
      OutColumn('Email', (p) => p.email, width: 24),
      OutColumn('GSTIN', (p) => p.gstin, width: 19),
      OutColumn('Note', (p) => p.note, width: 30),
      OutColumn('ID', (p) => p.id, width: 24),
    ],
    people,
    hidden: hidden,
  );
  return [sheet(name), sheet('$name, ${asItWas.toLowerCase()}', hidden: true)];
}

/// The bills between [from] and before [until], for whoever does the books: what
/// was sold, what was on the bills, and with [withSuppliers] what was bought.
///
/// Notes go off, so a column can be added up. A cancelled bill stands there with
/// its number and no money: a number that is missing is asked for.
List<OutSheet> billsFile(
  Iterable<InvoiceModel> bills, {
  required DateTime from,
  required DateTime until,
  required bool withSuppliers,
}) {
  final all =
      bills
          .where(
            (b) =>
                !b.isDraft &&
                !b.isNonTaxDocument &&
                !b.invoiceDate.isBefore(from) &&
                b.invoiceDate.isBefore(until),
          )
          .toList()
        ..sort((a, b) {
          final by = _dayOf(a.invoiceDate)!.compareTo(_dayOf(b.invoiceDate)!);
          return by != 0 ? by : a.invoiceNumber.compareTo(b.invoiceNumber);
        });
  final sold = [
    for (final b in all)
      if (!b.isVendorSide) b,
  ];
  final bought = [
    for (final b in all)
      if (b.isVendorSide) b,
  ];
  return [
    _bills('Bills', sold, suppliers: false),
    _lines('Goods on bills', sold),
    if (withSuppliers && bought.isNotEmpty) ...[
      _bills('Supplier bills', bought, suppliers: true),
      _lines('Goods on supplier bills', bought),
    ],
  ];
}

/// How many bills [billsFile] has for these days.
int billsIn(
  Iterable<InvoiceModel> bills, {
  required DateTime from,
  required DateTime until,
  required bool withSuppliers,
}) => bills
    .where(
      (b) =>
          !b.isDraft &&
          !b.isNonTaxDocument &&
          (withSuppliers || !b.isVendorSide) &&
          !b.invoiceDate.isBefore(from) &&
          b.invoiceDate.isBefore(until),
    )
    .length;

DateTime? _dayOf(DateTime? day) =>
    day == null ? null : DateTime(day.year, day.month, day.day);

double _r(double v) => (v * 100).roundToDouble() / 100;

/// Goods that came back and went back lower what the bills say.
bool _isNote(InvoiceModel b) => b.isCreditNote || b.isDebitNote;

OutSheet _bills(
  String name,
  List<InvoiceModel> bills, {
  required bool suppliers,
}) {
  Object? money(InvoiceModel b, double Function() of) {
    if (b.isCancelled) return null;
    final value = _r(of());
    return _isNote(b) && value != 0 ? -value : value;
  }

  OutColumn<InvoiceModel> sum(
    String heading,
    double Function(InvoiceModel) of,
  ) => OutColumn(
    heading,
    (b) => money(b, () => of(b)),
    width: 13,
    look: OutLook.money,
  );
  return OutSheet.of<InvoiceModel>(name, [
    OutColumn('Date', (b) => _dayOf(b.invoiceDate), width: 12),
    OutColumn('Bill number', (b) => b.invoiceNumber, width: 16),
    if (suppliers) OutColumn('Their number', (b) => b.supplierBillNumber),
    OutColumn('What', (b) => _isNote(b) ? b.typeLabel : 'Bill', width: 13),
    OutColumn(
      suppliers ? 'Supplier' : 'Customer',
      (b) => b.partyName,
      width: 28,
    ),
    OutColumn('GSTIN', (b) => b.partyGstin, width: 19),
    OutColumn(
      'Place of supply',
      (b) => GstHelpers.stateLabel(b.placeOfSupply),
      width: 18,
    ),
    sum('Before tax', (b) => b.taxableTotal),
    sum('CGST', (b) => GstExportService.taxOf(b).cgst),
    sum('SGST', (b) => GstExportService.taxOf(b).sgst),
    sum('IGST', (b) => GstExportService.taxOf(b).igst),
    sum('Rounded by', (b) => b.roundOff),
    sum('Total', (b) => b.grandTotal),
    sum('Paid', (b) => _isNote(b) ? 0 : b.amountPaid),
    sum('Left to pay', (b) => _isNote(b) ? 0 : b.outstanding),
    OutColumn(
      'Paid with',
      (b) => {for (final p in b.payments) p.methodLabel}.join(', '),
      width: 16,
    ),
    OutColumn('How it stands', (b) => b.statusLabel, width: 13),
  ], bills);
}

typedef _BillLine = ({InvoiceModel bill, InvoiceItem item, double share});

/// What was on the bills. A discount on a whole bill is shared out, so the lines
/// come to what the bill says.
OutSheet _lines(String name, List<InvoiceModel> bills) {
  final lines = [
    for (final b in bills)
      if (!b.isCancelled)
        for (final item in b.items) (bill: b, item: item, share: _share(b)),
  ];
  double before(_BillLine l) =>
      l.bill.beforeTax(l.item, l.item.lineTaxable) * l.share;
  double tax(_BillLine l) => before(l) * l.bill.taxRateOf(l.item) / 100;
  double sign(InvoiceModel b, double value) =>
      _isNote(b) && value != 0 ? -_r(value) : _r(value);
  return OutSheet.of<_BillLine>(name, [
    OutColumn('Date', (l) => _dayOf(l.bill.invoiceDate), width: 12),
    OutColumn('Bill number', (l) => l.bill.invoiceNumber, width: 16),
    OutColumn('Product', (l) => l.item.productName, width: 30),
    OutColumn('HSN code', (l) => l.item.hsnCode, width: 12),
    OutColumn(
      'How many',
      (l) => _isNote(l.bill) ? -l.item.quantity : l.item.quantity,
      width: 10,
    ),
    OutColumn('Unit', (l) => l.item.unit, width: 8),
    OutColumn('Price', (l) => l.item.unitPrice, look: OutLook.money),
    OutColumn('Discount %', (l) => l.item.discountPercent, width: 11),
    OutColumn('GST %', (l) => l.bill.taxRateOf(l.item), width: 8),
    OutColumn(
      'Before tax',
      (l) => sign(l.bill, before(l)),
      look: OutLook.money,
    ),
    OutColumn('GST', (l) => sign(l.bill, tax(l)), look: OutLook.money),
    OutColumn(
      'With GST',
      (l) => sign(l.bill, before(l) + tax(l)),
      look: OutLook.money,
    ),
  ], lines);
}

double _share(InvoiceModel b) {
  final all = b.items.fold(0.0, (sum, i) => sum + i.lineTaxable);
  return all > 0 ? (all - b.invoiceDiscount).clamp(0.0, all) / all : 1;
}
