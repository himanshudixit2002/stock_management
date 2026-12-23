import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/gst_helpers.dart';
import '../utils/invoice_tax_split.dart';
import 'excel_service.dart' show ExportResult;

/// Generates TallyPrime / Tally.ERP 9 compatible XML voucher import files.
class TallyExportService {
  TallyExportService._();

  static final _tallyDate = DateFormat('yyyyMMdd');

  static ExportResult exportVouchers(
    List<InvoiceModel> invoices,
    BillingSettings bs,
  ) {
    final xml = buildXml(invoices, bs);
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return ExportResult('tally_vouchers_$stamp.xml', utf8.encode(xml));
  }

  static String buildXml(List<InvoiceModel> invoices, BillingSettings bs) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<ENVELOPE>')
      ..writeln('  <HEADER><TALLYREQUEST>Import Data</TALLYREQUEST></HEADER>')
      ..writeln('  <BODY><IMPORTDATA><REQUESTDESC>')
      ..writeln('    <REPORTNAME>Vouchers</REPORTNAME>')
      ..writeln(
        '    <STATICVARIABLES><SVCURRENTCOMPANY>'
        '${_esc(bs.businessName.isNotEmpty ? bs.businessName : 'SmartShelfKart')}'
        '</SVCURRENTCOMPANY></STATICVARIABLES>',
      )
      ..writeln('  </REQUESTDESC><REQUESTDATA>');

    for (final inv in invoices) {
      if (inv.isDraft || inv.isCancelled || inv.isNonTaxDocument) continue;
      final vchType = switch (inv.invoiceType) {
        InvoiceType.sales => 'Sales',
        InvoiceType.purchase => 'Purchase',
        InvoiceType.creditNote => 'Credit Note',
        InvoiceType.debitNote => 'Debit Note',
        InvoiceType.deliveryChallan || InvoiceType.proforma => '',
      };
      if (vchType.isEmpty) continue;
      _writeVoucher(buf, inv, vchType);
    }

    buf
      ..writeln('  </REQUESTDATA></IMPORTDATA></BODY>')
      ..writeln('</ENVELOPE>');
    return buf.toString();
  }

  static void _writeVoucher(
    StringBuffer buf,
    InvoiceModel inv,
    String vchType,
  ) {
    final date = _tallyDate.format(inv.invoiceDate);
    final party = inv.partyName.isNotEmpty ? inv.partyName : 'Cash Party';
    final taxable = inv.taxableTotal;
    final split = (inv.cgstTotal > 0 || inv.sgstTotal > 0 || inv.igstTotal > 0)
        ? GstSplit(
            cgst: inv.cgstTotal,
            sgst: inv.sgstTotal,
            igst: inv.igstTotal,
            isInterState: inv.isInterState,
          )
        : GstHelpers.splitTax(inv.totalTax, isInterState: inv.isInterState);
    // In Tally XML, debits are negative and credits are positive.
    final debitParty = inv.isSales || inv.isDebitNote;
    final partyAmt = debitParty ? -inv.grandTotal : inv.grandTotal;
    final ledgerSign = debitParty ? 1.0 : -1.0;
    final baseLedger = inv.isPurchase || inv.isDebitNote
        ? 'Purchase Account'
        : 'Sales Account';
    final taxPrefix = inv.isPurchase || inv.isDebitNote ? 'Input' : 'Output';

    buf
      ..writeln('    <TALLYMESSAGE xmlns:UDF="TallyUDF">')
      ..writeln('      <VOUCHER VCHTYPE="$vchType" ACTION="Create">')
      ..writeln('        <DATE>$date</DATE>')
      ..writeln('        <VOUCHERTYPENAME>$vchType</VOUCHERTYPENAME>')
      ..writeln(
        '        <VOUCHERNUMBER>${_esc(inv.invoiceNumber)}</VOUCHERNUMBER>',
      )
      ..writeln('        <PARTYLEDGERNAME>${_esc(party)}</PARTYLEDGERNAME>')
      ..writeln(
        '        <PERSISTEDVIEW>Accounting Voucher View</PERSISTEDVIEW>',
      );
    if (inv.partyGstin.isNotEmpty) {
      buf.writeln('        <PARTYGSTIN>${_esc(inv.partyGstin)}</PARTYGSTIN>');
    }
    _ledgerEntry(buf, party, partyAmt, isDeemedPositive: debitParty);
    _ledgerEntry(
      buf,
      baseLedger,
      ledgerSign * taxable,
      isDeemedPositive: !debitParty,
    );
    if (split.cgst > 0) {
      _ledgerEntry(
        buf,
        '$taxPrefix CGST',
        ledgerSign * split.cgst,
        isDeemedPositive: !debitParty,
      );
    }
    if (split.sgst > 0) {
      _ledgerEntry(
        buf,
        '$taxPrefix SGST',
        ledgerSign * split.sgst,
        isDeemedPositive: !debitParty,
      );
    }
    if (split.igst > 0) {
      _ledgerEntry(
        buf,
        '$taxPrefix IGST',
        ledgerSign * split.igst,
        isDeemedPositive: !debitParty,
      );
    }
    if (inv.roundOff != 0) {
      _ledgerEntry(
        buf,
        'Round Off',
        ledgerSign * inv.roundOff,
        isDeemedPositive: !debitParty,
      );
    }
    buf
      ..writeln('      </VOUCHER>')
      ..writeln('    </TALLYMESSAGE>');
  }

  static void _ledgerEntry(
    StringBuffer buf,
    String name,
    double amount, {
    required bool isDeemedPositive,
  }) {
    buf
      ..writeln('        <ALLLEDGERENTRIES.LIST>')
      ..writeln('          <LEDGERNAME>${_esc(name)}</LEDGERNAME>')
      ..writeln(
        '          <ISDEEMEDPOSITIVE>${isDeemedPositive ? 'Yes' : 'No'}</ISDEEMEDPOSITIVE>',
      )
      ..writeln('          <AMOUNT>${amount.toStringAsFixed(2)}</AMOUNT>')
      ..writeln('        </ALLLEDGERENTRIES.LIST>');
  }

  static String _esc(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}
