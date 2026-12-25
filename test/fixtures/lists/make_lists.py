#!/usr/bin/env python3
"""Makes the small lists in this folder: python3 make_lists.py

Each one has something that a real file has and that went wrong once. The XML is
written by hand, because it has to be what WPS, Google Sheets or an accounting
program writes, not what a library makes of it. Shops, people and prices are
made up.
"""
import os
import re
import zipfile
from xml.sax.saxutils import escape

HERE = os.path.dirname(os.path.abspath(__file__))
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
PKG = 'http://schemas.openxmlformats.org/package/2006/relationships'


class Raw:
    """A cell given as XML: its type, its style, what is in it."""

    def __init__(self, inner, t=None, s=None):
        self.inner, self.t, self.s = inner, t, s


def n(value, s=None):
    return Raw(f'<v>{value}</v>', s=s)


def f(formula, result, s=None, t=None):
    return Raw(f'<f>{escape(formula)}</f><v>{result}</v>', t=t, s=s)


def letters(i):
    out = ''
    i += 1
    while i:
        i, rest = divmod(i - 1, 26)
        out = chr(65 + rest) + out
    return out


def book(name, sheets, formats=(), merges=None):
    """[sheets] is [(name, {row number: [cells]})]. [formats] are the number
    formats of style 1, 2, …: a built-in id or (id, code)."""
    words = []

    def cell(value, at):
        if value is None or value == '':
            return ''
        if isinstance(value, Raw):
            t = f' t="{value.t}"' if value.t else ''
            s = f' s="{value.s}"' if value.s else ''
            return f'<c r="{at}"{s}{t}>{value.inner}</c>'
        if isinstance(value, (int, float)):
            return f'<c r="{at}"><v>{value}</v></c>'
        if value not in words:
            words.append(value)
        return f'<c r="{at}" t="s"><v>{words.index(value)}</v></c>'

    parts = {}
    for i, (_, rows) in enumerate(sheets, 1):
        body = ''.join(
            f'<row r="{r}">'
            + ''.join(cell(v, f'{letters(c)}{r}') for c, v in enumerate(cells))
            + '</row>'
            for r, cells in rows.items()
        )
        joined = (merges or {}).get(i, [])
        merged = (
            f'<mergeCells count="{len(joined)}">'
            + ''.join(f'<mergeCell ref="{m}"/>' for m in joined)
            + '</mergeCells>'
            if joined
            else ''
        )
        parts[f'xl/worksheets/sheet{i}.xml'] = (
            f'<worksheet {NS}><sheetData>{body}</sheetData>{merged}</worksheet>'
        )
    own = [x for x in formats if isinstance(x, tuple)]
    ids = [0] + [x[0] if isinstance(x, tuple) else x for x in formats]
    parts['xl/styles.xml'] = (
        f'<styleSheet {NS}>'
        + (
            f'<numFmts count="{len(own)}">'
            + ''.join(
                f'<numFmt numFmtId="{i}" formatCode="{escape(c, {chr(34): "&quot;"})}"/>'
                for i, c in own
            )
            + '</numFmts>'
            if own
            else ''
        )
        + '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="1"><fill><patternFill patternType="none"/></fill></fills>'
        '<borders count="1"><border/></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0"/></cellStyleXfs>'
        f'<cellXfs count="{len(ids)}">'
        + ''.join(
            f'<xf numFmtId="{i}" fontId="0" fillId="0" borderId="0" xfId="0"/>'
            for i in ids
        )
        + '</cellXfs></styleSheet>'
    )
    parts['xl/sharedStrings.xml'] = (
        f'<sst {NS} count="{len(words)}" uniqueCount="{len(words)}">'
        + ''.join(
            f'<si><t xml:space="preserve">{escape(w)}</t></si>' for w in words
        )
        + '</sst>'
    )
    parts['xl/workbook.xml'] = (
        f'<workbook {NS} xmlns:r="{REL}"><sheets>'
        + ''.join(
            f'<sheet name="{escape(s)}" sheetId="{i}" r:id="rId{i}"/>'
            for i, (s, _) in enumerate(sheets, 1)
        )
        + '</sheets></workbook>'
    )
    count = len(sheets)
    parts['xl/_rels/workbook.xml.rels'] = (
        f'<Relationships xmlns="{PKG}">'
        + ''.join(
            f'<Relationship Id="rId{i}" Type="{REL}/worksheet" '
            f'Target="worksheets/sheet{i}.xml"/>'
            for i in range(1, count + 1)
        )
        + f'<Relationship Id="rId{count + 1}" Type="{REL}/styles" Target="styles.xml"/>'
        f'<Relationship Id="rId{count + 2}" Type="{REL}/sharedStrings" '
        'Target="sharedStrings.xml"/></Relationships>'
    )
    parts['_rels/.rels'] = (
        f'<Relationships xmlns="{PKG}"><Relationship Id="rId1" '
        f'Type="{REL}/officeDocument" Target="xl/workbook.xml"/></Relationships>'
    )
    kind = 'application/vnd.openxmlformats-officedocument.spreadsheetml'
    parts['[Content_Types].xml'] = (
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{kind}.sheet.main+xml"/>'
        + ''.join(
            f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="{kind}.worksheet+xml"/>'
            for i in range(1, count + 1)
        )
        + f'<Override PartName="/xl/styles.xml" ContentType="{kind}.styles+xml"/>'
        f'<Override PartName="/xl/sharedStrings.xml" ContentType="{kind}.sharedStrings+xml"/>'
        '</Types>'
    )
    with zipfile.ZipFile(os.path.join(HERE, name), 'w', zipfile.ZIP_DEFLATED) as z:
        for path in ['[Content_Types].xml', *[p for p in parts if p[0] != '[']]:
            # The same bytes each time, whenever this runs.
            info = zipfile.ZipInfo(path, (2025, 12, 25, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(
                info,
                '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                + parts[path],
            )


def text(name, content, encoding='utf-8'):
    with open(os.path.join(HERE, name), 'wb') as out:
        out.write(content.encode(encoding))


# 1. A wholesaler's rate list: a name on top, headings in row 4, the kind of
# goods on lines of its own, a line of thanks at the end.
book(
    'wholesaler.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Gupta Traders'],
                2: ['Rate List December 2025'],
                4: ['S.No', 'Item', 'Pack', 'MRP', 'Rate', 'GST%'],
                5: ['BISCUITS'],
                6: [1, 'Parle G', '70g', 10, 8.6, 5],
                7: [2, 'Good Day Cashew', '60g', '₹10', '₹8.75', '5%'],
                8: [3, 'Marie Gold', '250 g', 'Rs.40', 'Rs. 34.50', '5%'],
                9: ['SOAP'],
                10: [4, 'Lux Soap', '100g', 38, 33.2, 5],
                11: [5, 'Dettol', '4x125g', '1,200.00', '1,050.50', 18],
                13: ['HAIR'],
                14: [6, 'Clinic Plus', '1 ltr', '620/-', '540/-', 'GST 5'],
                16: ['Prices may change without notice'],
            },
        )
    ],
    merges={1: ['A1:F1', 'A2:F2']},
)

# 2. A shop's own stock. The brand, the place and the supplier are "names" too,
# and numbers are typed with their unit.
book(
    'own_stock.xlsx',
    [
        (
            'Stock',
            {
                1: ['Item Name', 'Brand Name', 'Godown Name', 'Supplier Name',
                    'Cl. Stock', 'Min Qty', 'Unit', 'P.Rate', 'S.Rate', 'M.R.P.',
                    'HSN/SAC', 'GST Rate', 'Item Code'],
                2: ['Lux Soap', 'HUL', 'Main', 'Gupta Traders', '24 pcs', 6, 'Nos',
                    33.2, 36, 38, 34011110, 0.18, 8901030704833],
                3: ['Parle G', 'Parle', 'Main', 'Gupta Traders', '10 box', 2, 'Box',
                    '₹206.40', '₹230', '₹240', 1905, '5%', 8901719110078],
                4: ['Amul Butter 100g', 'Amul', 'Fridge', '', '1,200', 10, 'Pcs',
                    'Rs.52', 'Rs.60', 'Rs.62', 402, 5, 'NA'],
                5: ['Loose Sugar', '', 'Main', 'Metro', '12.5 kg', '', 'Kg',
                    41, 45, '', 1701, 'Nil', ''],
                6: ['Old Mill Tea', 'Tata', 'Main', '', -7, '', 'Pcs',
                    110, 120, 125, 902, 5, ''],
                7: ['Total', '', '', '', 1239],
            },
        )
    ],
)

# 3. Hindi.
book(
    'hindi.xlsx',
    [
        (
            'माल',
            {
                1: ['क्रमांक', 'सामान का नाम', 'मात्रा', 'खरीद', 'दाम', 'एमआरपी'],
                2: ['१', 'पारले जी', '२४ पीस', '₹८.६०', '१०', '१०'],
                3: ['२', 'टाटा नमक 1 किलो', '१२', '२२', '२५ रुपये', '२८'],
                4: ['३', 'चीनी', '५० किलो', '४१', '४५', ''],
                5: ['कुल', '', '८६'],
            },
        )
    ],
)

# 4. Last saved by WPS: it writes the money formats out, under numbers that
# belong to Excel.
book(
    'wps_money.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Product Name', 'Qty', 'Purchase Price', 'Sale Price'],
                2: ['Lux Soap', n(24, 1), n('33.200000000000003', 2), n(36, 3)],
                3: ['Dettol', n(1200, 1), n('1050.5', 2), n(1200, 4)],
            },
        )
    ],
    formats=[
        (41, r'_ * #,##0_ ;_ * \-#,##0_ ;_ * "-"_ ;_ @_ '),
        (43, r'_ * #,##0.00_ ;_ * \-#,##0.00_ ;_ * "-"??_ ;_ @_ '),
        (44, r'_ "₹"* #,##0.00_ ;_ "₹"* \-#,##0.00_ ;_ "₹"* "-"??_ ;_ @_ '),
        (42, r'_ "₹"* #,##0_ ;_ "₹"* \-#,##0_ ;_ "₹"* "-"_ ;_ @_ '),
    ],
)

# 5. Prices and counts that are worked out. The result stands beside the
# formula. A filled-down formula has its text only in the first cell.
book(
    'formulas.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Product Name', 'Cost', 'Selling Price', 'Shop', 'Godown',
                    'Quantity', 'Category'],
                2: ['Lux Soap', 100, f('B2*1.2', 120), 4, 20,
                    Raw('<f t="shared" ref="F2:F4" si="0">D2+E2</f><v>24</v>'),
                    f('"So"&"ap"', 'Soap', t='str')],
                3: ['Dettol', 50, f('B3*1.2', 60), 6, 0,
                    Raw('<f t="shared" si="0"/><v>6</v>'), 'Soap'],
                4: ['Vim Bar', 8, f('VLOOKUP(A4,X!A:B,2,0)', '#N/A', t='e'), 1, 2,
                    Raw('<f t="shared" si="0"/><v>3</v>'), 'Soap'],
            },
        )
    ],
)

# 6. GST in cells shown as percentages, and rates that have ended.
book(
    'percent.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Item', 'Price', 'Tax Rate'],
                2: ['Lux Soap', 38, n(0.05, 1)],
                3: ['Cement', 390, n(0.18, 1)],
                4: ['Rough diamond', 9000, n(0.0025, 2)],
                5: ['Gold chain', 60000, n(0.03, 1)],
                6: ['Cola', 40, n(0.4, 1)],
                7: ['Milk', 30, n(0, 1)],
                8: ['Pen', 10, None],
                9: ['Umbrella', 300, n(0.12, 1)],
                10: ['Paint', 900, n(0.28, 1)],
            },
        )
    ],
    formats=[9, 10],
)

# 7. Made by Google Sheets: every number has a point, big ones an E.
book(
    'google_sheets.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Product Name', 'Barcode', 'Quantity', 'Selling Price', 'HSN'],
                2: ['Dairy Milk', n('8.901233018737E12'), n('42.0'), n('45.0'),
                    n('1806.0')],
                3: ['Lux Soap', n('8.901030704833E12'), n('24.0'), n('37.5'),
                    n('3.401111E7')],
            },
        )
    ],
)
book(
    'google_people.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Name', 'Phone', 'Balance'],
                2: ['Ramesh Kumar', n('9.87654321E9'), n('450.0')],
                3: ['Suresh', n('9.123456789E9'), n('-300.0')],
                4: ['Meena Stores', '+91 98111 22233', '1,250 Dr'],
                5: ['Anil', '', '80 Cr'],
            },
        )
    ],
)

# 8. A CSV from a computer set to another country.
text(
    'semicolons.csv',
    'Product Name;Qty;Cost Price;Selling Price\r\n'
    'Lux Soap;24;33,20;36,50\r\n'
    '"Dettol; big";1.200;105,50;120\r\n'.replace('1.200', '1200'),
)

# 9. "Unicode text" out of Excel: two bytes a letter, tabs between.
text(
    'unicode_text.txt',
    '\ufeffItem\tStock\tRate\r\nपारले जी\t24\t10\r\nLux Soap\t12\t38\r\n',
    'utf-16-le',
)

# 10. Plain "CSV" out of Excel on Windows.
text(
    'windows.csv',
    'Item Name,Size,MRP,Sale Price\r\n'
    'Nescaf\u00e9 Classic,50 g,190,185\r\n'
    'PVC Pipe \u2013 grey,\u00bd inch,75,70\r\n'
    '"Tape 1/2"" white",,12,10\r\n',
    'cp1252',
)

# 11. Sizes that Excel made dates of: 1/2 and 3/4 inch.
book(
    'sizes_as_dates.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Item', 'Size', 'Rate', 'Qty'],
                2: ['Elbow', n(45689, 1), 12, 40],
                3: ['Elbow', n(45750, 1), 18, 30],
                4: ['Elbow', '1 inch', 25, 20],
            },
        )
    ],
    formats=[(164, 'd/m')],
)

# 12. A sheet for each company, all alike, and one with something else.
book(
    'sheet_for_each.xlsx',
    [
        (
            'HUL',
            {
                1: ['Item', 'MRP', 'Net Rate'],
                2: ['Lux Soap', 38, 33.2],
                3: ['Surf Excel 1kg', 160, 141],
            },
        ),
        (
            'ITC',
            {
                1: ['Item', 'MRP', 'Net Rate'],
                2: ['Classmate Notebook', 60, 51],
            },
        ),
        ('Our bank', {1: ['Pay to', 'Gupta Traders'], 2: ['Branch', 'Karol Bagh']}),
    ],
)

# 13. "No barcode" in the words of other programs.
book(
    'no_barcodes.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Product Name', 'Barcode', 'Quantity', 'Selling Price'],
                2: ['Lux Soap', 'NA', 10, 38],
                3: ['Dettol', 'NA', 20, 120],
                4: ['Vim Bar', '-', 30, 10],
                5: ['Surf Excel', '-', 40, 160],
                6: ['Rin', 0, 50, 20],
                7: ['Colgate', 0, 60, 55],
                8: ['Dabur Honey', Raw('<is><t>8.90123E+12</t></is>', t='inlineStr'),
                    5, 199],
            },
        )
    ],
)

# 14. The category written once beside several rows that are joined.
book(
    'joined_categories.xlsx',
    [
        (
            'Sheet1',
            {
                1: ['Category', 'Product Name', 'Selling Price', 'Stock'],
                2: ['Soap', 'Lux Soap', 38, 10],
                3: [None, 'Dettol', 120, 20],
                4: [None, 'Vim Bar', 10, 30],
                5: ['Biscuits', 'Parle G', 10, 40],
                6: [None, 'Marie Gold', 40, 50],
            },
        )
    ],
    merges={1: ['A2:A4', 'A5:A6']},
)

# What people owe, as myBillBook has it: two columns, one for each way.
text(
    'parties.csv',
    'Party Name,Mobile Number,Party Type,Receivable Balance,Payable Balance\n'
    'Ramesh Kumar,9876543210,Customer,450,0\n'
    'Metro Distributors,9811122233,Supplier,0,"3,200"\n',
)

# No headings at all.
text(
    'no_headings.csv',
    'Lux Soap,Soap,12,33,38\nDettol,Soap,20,105,120\nParle G,Biscuits,48,8.6,10\n'
    'Marie Gold,Biscuits,24,34.5,40\n',
)

# Some billing programs save a web page and call it Excel.
text(
    'web_page.xls',
    '<html><body><table border="1"><tr><th>Item Name</th><th>Qty</th>'
    '<th>Sale Rate</th></tr><tr><td>Lux &amp; Dove</td><td>24</td><td>38.00</td></tr>'
    '<tr><td>Dettol</td><td>12</td><td>120.00</td></tr></table></body></html>',
)

print('made', len([x for x in os.listdir(HERE) if not x.endswith('.py')]), 'lists')
