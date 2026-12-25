import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/list_words.dart';

/// Headings as they stand over Indian lists, by what is under them. "|" parts
/// them.
const _goods = {
  ListField.name:
      'Item|Items|Particulars|Product|Product Name|Item Name|Item Name*|'
      'Description of Goods|Material|Article|Item Description|नाम|'
      'सामान का नाम|Prod. Name|Item Desc.|Name of the Item|Goods Description|'
      'माल का नाम|Name of Medicine|Product Desc|Item Particulars|Stock Item|'
      'माल का विवरण|'
      'ItemName|item_name|ProductName|Item Name / Description|Goods Name|वस्तु नाम|Items Name|Product Details|Description of Item',
  ListField.company:
      'Company|Brand|Brand Name|Company Name|Make|Mfg|Mfg. Co.|कंपनी|'
      'कंपनी का नाम|Company / Brand|'
      'ब्रैंड|Manufacturer Name|Brand/Company',
  ListField.category:
      'Category|Group|Item Group|Type|Department|Product Category|'
      'Item Category|श्रेणी|'
      'Main Category|Product Type',
  ListField.size:
      'Size|Pack|Packing|Weight|Colour|Pack Size|Net Wt.|'
      'Colour/Size|Model No|Flavour|Size/Colour|Sub Category',
  ListField.sell:
      'Selling Price|Sale Price|Sale Rate|S.Rate|SP|Retail Price|SP (Rs)|'
      'Retail Rate|Sell Rate|Customer Price|Sale Price (incl. GST)|'
      'Selling (₹)|बिक्री रेट|Our Price|'
      'SalePrice|sale_price|Selling Rate (Rs.)|Sell|Offer Price|MOP|Billing Rate|बेचान दर',
  ListField.cost:
      'Cost Price|Purchase Price|Purchase Rate|P.Rate|Cost|Landing Cost|'
      'Dealer Price|PTR|Net Rate|खरीद मूल्य|Pur. Rate|Purchase Cost|'
      'Net Landing|Dlr Price|Purchase|Landing Price|Rate to Retailer|'
      'Pur Price|खरीद रेट|Purchase Price (₹)|'
      'PurchasePrice|Buy Price|Buying Rate|NLC|Cost/Unit|Basic|खरीद भाव',
  ListField.rate:
      'Rate|Price|Rate/Pc|Unit Price|Price per unit|दाम|भाव|दर|'
      'Ex-GST Rate|Rate (Inc Tax)|List Price|मूल्य (₹)',
  ListField.mrp:
      'MRP|M.R.P.|MRP (₹)|MRP (Incl. of all taxes)|M R P|M.R.P (Rs.)|'
      'Print Rate|'
      'MRP per unit|Mrp Rs|MaxRetailPrice',
  ListField.stock:
      'Quantity|Qty|Qty.|Stock|Closing Stock|Cl. Stock|Bal Qty|'
      'Opening Stock|Opening stock quantity|Available|Current Stock|मात्रा|'
      'स्टॉक|Avl Qty|Bal. Qty.|Physical Stock|Qty in hand|Stk|'
      'Stock Available|Closing Balance Qty|Total Pcs|Stock (Pcs)|'
      'Balance Stock|Remaining|Remaining Qty|Available Stock Qty|On Hand Qty|शेष मात्रा|StockQty|Current Stock Quantity|Qty Available|Left|Godown Stock',
  ListField.hsn:
      'HSN|HSN Code|HSN/SAC|HSN Code No.|HSN Number|HSN/SAC Code|'
      'HSNCode|HSN / SAC Code',
  ListField.gst:
      'GST|GST %|GST%|GST Rate|Tax Rate|Tax %|IGST %|GST (%)|GST Slab|'
      'Rate of GST|जीएसटी %|GST Tax Rate(%)|'
      'Tax (%)|GST Percentage|GST in %',
  ListField.barcode:
      'Barcode|Bar Code|EAN|Item Code|SKU|Part No|EAN No|Bar Code No.|'
      'Article Code|Barcode No|'
      'SKU ID|Product ID|Material Code|Barcode/EAN|Barcode Number',
  ListField.unit:
      'Unit|UOM|Units|Unit of Measure|Base Unit|'
      'Unit Name',
  ListField.supplier:
      'Supplier|Vendor|Supplier Name|Vendor Name|Preferred Vendor|'
      'Distributor Name',
  ListField.low:
      'Min Stock|Low stock limit|Low Stock Threshold|Reorder Level|'
      'Re-order Level|Minimum Qty|Min Qty|Minimum stock quantity|'
      'Min. Stock Level',
  ListField.place:
      'Godown|Location|Rack No|Rack No.|Godown Name|'
      'Rack Number|Storage Location',
  ListField.inPack:
      'Units Per Pack|Pcs per box|Case Size|Pcs/Case|Qty/Box|Pcs per Carton',
  ListField.skip:
      'S.No|S.No.|Sr No.|Sl.No.|#No|Total Amount|Amount (Rs.)|Amount|'
      'Stock Value|क्रमांक|'
      'Closing Stock Value|Created Date',
  ListField.notBrought: 'Batch No.|Expiry Date|Exp. Date|Discount|Disc %',
};

const _people = {
  ListField.name:
      'Name|Party Name|Party Name*|Customer Name|Supplier Name|Ledger Name|'
      'Particulars|ग्राहक का नाम',
  ListField.phone:
      'Phone|Phone No.|Mobile|Mobile Number|Contact No|WhatsApp|फोन',
  ListField.balance: 'Balance|Opening Balance|Closing Balance|Udhar|बाकी',
  ListField.toGet: "You'll Get|Receivable Balance|Debit|Dr|To Receive|लेना है",
  ListField.toGive: "You'll Give|Payable Balance|Credit|Cr|Advance|देना है",
  ListField.gstin: 'GSTIN|GST No|GSTIN/UIN|GST Number',
  ListField.address: 'Address|Billing Address|City|पता',
};

void main() {
  String said(HeadingMeaning? m) => m?.field.name ?? 'nothing';

  for (final (kind, table) in [('goods', _goods), ('people', _people)]) {
    test('headings over $kind', () {
      final wrong = <String>[];
      var all = 0;
      for (final MapEntry(key: field, value: headings) in table.entries) {
        for (final heading in headings.split('|')) {
          all++;
          final got = meaningOf(heading, people: kind == 'people');
          if (got?.field != field) wrong.add('$heading: ${said(got)}');
        }
      }
      expect(wrong, isEmpty, reason: '${wrong.length} of $all');
    });
  }

  test('a part of a heading is only a guess', () {
    expect(meaningOf('Rate')!.sure, isTrue);
    expect(meaningOf('Party Group Name XYZ Category')!.sure, isFalse);
    expect(meaningOf('Remember me'), isNull);
    expect(meaningOf(''), isNull);
    expect(meaningOf('₹'), isNull);
  });

  test('whether GST is in a price', () {
    expect(meaningOf('Sale Price (incl. GST)')!.withTax, isTrue);
    expect(meaningOf('Rate excluding tax')!.withTax, isFalse);
    expect(meaningOf('Purchase Rate without GST')!.withTax, isFalse);
    expect(meaningOf('Rate')!.withTax, isNull);
  });
}
