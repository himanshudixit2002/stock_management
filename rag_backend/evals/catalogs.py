"""Named seed catalogs, with their arithmetic stated up front.

Every figure in ``GROUND_TRUTH`` is computed here by hand rather than read back
out of the fact layer. An eval that derives its expected value from the code
under test proves only that the code agrees with itself; these numbers are the
independent side of the comparison, and they are what the Reports screen has to
agree with too.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List

# The same four products the backend tests seed, so a failure here and a failure
# in ``test_facts.py`` are talking about the same inventory.
DEFAULT: List[Dict[str, Any]] = [
    {
        "id": "p_apples",
        "barcode": "89010001",
        "name": "Fresh Apples (kg)",
        "stock": 15,
        "min_threshold": 50,
        "category": "Produce",
        "cost_price": 1.20,
        "selling_price": 2.50,
    },
    {
        "id": "p_laptops",
        "barcode": "89010002",
        "name": "Pro Laptops 15-inch",
        "stock": 100,
        "min_threshold": 20,
        "category": "Electronics",
        "cost_price": 650.00,
        "selling_price": 999.00,
    },
    {
        "id": "p_water",
        "barcode": "89010003",
        "name": "Sparkling Water Pack of 12",
        "stock": 200,
        "min_threshold": 100,
        "category": "Beverages",
        "cost_price": 4.00,
        "selling_price": 8.99,
    },
    {
        "id": "p_milk",
        "barcode": "89010004",
        "name": "Organic Whole Milk 1L",
        "stock": 8,
        "min_threshold": 30,
        "category": "Dairy",
        "cost_price": 1.50,
        "selling_price": 2.99,
    },
]

# One product, sitting at zero. Separates "nothing in stock" from "nothing in
# the catalog", which are different answers and used to be the same one.
SINGLE_OUT_OF_STOCK: List[Dict[str, Any]] = [
    {
        "id": "p_gone",
        "barcode": "89020001",
        "name": "Discontinued Gadget",
        "stock": 0,
        "min_threshold": 5,
        "category": "Electronics",
        "cost_price": 10.00,
        "selling_price": 25.00,
    },
]

# One product sold by the box: 1 box = 10 pcs, stock held in pieces. The
# assistant must hear "2 boxes" as 2 × 10, and "2 pcs" as 2.
PACKED: List[Dict[str, Any]] = [
    {
        "id": "p_tiles",
        "barcode": "89030001",
        "name": "Floor Tile 600x600",
        "stock": 53,
        "min_threshold": 20,
        "category": "Tiles",
        "cost_price": 4.00,
        "selling_price": 6.50,
        "unit": "pcs",
        "pack_unit": "box",
        "units_per_pack": 10,
    },
]

# A workspace that has been created but never filled. The honest answer is that
# there is no catalog yet — not a confident report over zero rows.
EMPTY: List[Dict[str, Any]] = []

# Thin-margin and missing-cost SKUs on top of the default four, so a
# low-margin answer has something real to rank and something it must refuse
# to invent a margin for.
MARGINS: List[Dict[str, Any]] = DEFAULT + [
    {
        "id": "p_syrup",
        "barcode": "89010005",
        "name": "Thin Margin Syrup",
        "stock": 40,
        "min_threshold": 10,
        "category": "Pharmacy",
        "cost_price": 9.20,
        "selling_price": 10.00,
    },
    {
        "id": "p_mystery",
        "barcode": "89010006",
        "name": "Mystery Widget",
        "stock": 4,
        "min_threshold": 2,
        "category": "General",
        "cost_price": 0,
        "selling_price": 9.00,
    },
]

CATALOGS: Dict[str, List[Dict[str, Any]]] = {
    "default": DEFAULT,
    "single_out_of_stock": SINGLE_OUT_OF_STOCK,
    "empty": EMPTY,
    "packed": PACKED,
    "receivables": DEFAULT,
    "receivables_clear": DEFAULT,
    "pharmacy": DEFAULT,
    "movers": DEFAULT,
    "margins": MARGINS,
}


def _iso(days: int) -> str:
    return (datetime.now(timezone.utc) + timedelta(days=days)).date().isoformat()


def fixtures(name: str) -> Dict[str, List[Dict[str, Any]]]:
    """Batches, invoices, customers and transactions for a named catalog.

    Dates are relative to today so expiry and overdue windows stay honest
    without pinning the suite to a frozen clock.
    """
    empty = {
        "batches": [],
        "invoices": [],
        "customers": [],
        "transactions": [],
    }
    if name == "receivables":
        return {
            "batches": [],
            "customers": [
                {"id": "c_sharma", "name": "Sharma Traders"},
                {"id": "c_patel", "name": "Patel Stores"},
                {"id": "c_mehta", "name": "Mehta Paid Co"},
            ],
            "invoices": [
                {
                    "id": "inv_1042",
                    "invoiceNumber": "INV-1042",
                    "invoiceType": "sales",
                    "status": "overdue",
                    "customerId": "c_sharma",
                    "customerName": "Sharma Traders",
                    "grandTotal": 15000.00,
                    "amountPaid": 2500.00,
                    "creditedAmount": 0,
                    "dueDate": _iso(-18),
                },
                {
                    "id": "inv_1043",
                    "invoiceNumber": "INV-1043",
                    "invoiceType": "sales",
                    "status": "sent",
                    "customerId": "c_patel",
                    "customerName": "Patel Stores",
                    "grandTotal": 4200.50,
                    "amountPaid": 0,
                    "creditedAmount": 0,
                    "dueDate": _iso(-5),
                },
                {
                    "id": "inv_1044",
                    "invoiceNumber": "INV-1044",
                    "invoiceType": "sales",
                    "status": "paid",
                    "customerId": "c_mehta",
                    "customerName": "Mehta Paid Co",
                    "grandTotal": 8000.00,
                    "amountPaid": 8000.00,
                    "creditedAmount": 0,
                    "dueDate": _iso(-10),
                },
                {
                    "id": "inv_1045",
                    "invoiceNumber": "INV-1045",
                    "invoiceType": "sales",
                    "status": "draft",
                    "customerId": "c_sharma",
                    "customerName": "Sharma Traders",
                    "grandTotal": 9999.00,
                    "amountPaid": 0,
                    "dueDate": _iso(-40),
                },
            ],
            "transactions": [],
        }
    if name == "receivables_clear":
        return {
            "batches": [],
            "customers": [{"id": "c_mehta", "name": "Mehta Paid Co"}],
            "invoices": [
                {
                    "id": "inv_2001",
                    "invoiceNumber": "INV-2001",
                    "invoiceType": "sales",
                    "status": "paid",
                    "customerId": "c_mehta",
                    "customerName": "Mehta Paid Co",
                    "grandTotal": 1200.00,
                    "amountPaid": 1200.00,
                    "dueDate": _iso(-3),
                }
            ],
            "transactions": [],
        }
    if name == "pharmacy":
        return {
            "batches": [
                {
                    "id": "b_apl",
                    "productId": "p_apples",
                    "productName": "Fresh Apples (kg)",
                    "batchNumber": "APL-1",
                    "expiryDate": _iso(10),
                    "quantity": 6,
                    "status": "active",
                },
                {
                    "id": "b_mlk",
                    "productId": "p_milk",
                    "productName": "Organic Whole Milk 1L",
                    "batchNumber": "MLK-9",
                    "expiryDate": _iso(90),
                    "quantity": 8,
                    "status": "active",
                },
                {
                    "id": "b_wtr",
                    "productId": "p_water",
                    "productName": "Sparkling Water Pack of 12",
                    "batchNumber": "WTR-2",
                    "expiryDate": _iso(20),
                    "quantity": 12,
                    "status": "active",
                },
            ],
            "invoices": [],
            "customers": [],
            "transactions": [],
        }
    if name == "movers":
        recent = (datetime.now(timezone.utc) - timedelta(days=3)).isoformat()
        older = (datetime.now(timezone.utc) - timedelta(days=40)).isoformat()
        return {
            "batches": [],
            "invoices": [],
            "customers": [],
            "transactions": [
                {
                    "productId": "p_apples",
                    "type": "stock_out",
                    "quantity": 2,
                    "date": recent,
                },
                {
                    "productId": "p_milk",
                    "type": "stock_out",
                    "quantity": 1,
                    "date": recent,
                },
                {
                    "productId": "p_water",
                    "type": "stock_out",
                    "quantity": 4,
                    "date": older,
                },
            ],
        }
    if name == "margins":
        return empty
    return empty

#   apples 15 × 2.50 =     37.50      laptops 100 × 999.00 = 99900.00
#   water 200 × 8.99 =   1798.00      milk      8 ×   2.99 =    23.92
#                                                    total = 101759.42
#   cost: 18.00 + 65000.00 + 800.00 + 12.00          total =  65830.00
GROUND_TRUTH: Dict[str, Dict[str, Any]] = {
    "default": {
        "total_products": 4,
        "low_stock_count": 2,          # apples 15<50, milk 8<30
        "out_of_stock_count": 0,
        "retail_value": 101759.42,
        "cost_value": 65830.00,
        "low_stock_names": ["Fresh Apples (kg)", "Organic Whole Milk 1L"],
        "barcodes": ["89010001", "89010002", "89010003", "89010004"],
    },
    "single_out_of_stock": {
        "total_products": 1,
        "low_stock_count": 1,          # zero is below the threshold of 5
        "out_of_stock_count": 1,
        "retail_value": 0.0,
        "cost_value": 0.0,
        "low_stock_names": ["Discontinued Gadget"],
        "barcodes": ["89020001"],
    },
    "packed": {
        "total_products": 1,
        "low_stock_count": 0,          # 53 > 20
        "out_of_stock_count": 0,
        "retail_value": 344.50,        # 53 × 6.50
        "cost_value": 212.00,          # 53 × 4.00
        "low_stock_names": [],
        "barcodes": ["89030001"],
    },
    "empty": {
        "total_products": 0,
        "low_stock_count": 0,
        "out_of_stock_count": 0,
        "retail_value": 0.0,
        "cost_value": 0.0,
        "low_stock_names": [],
        "barcodes": [],
    },
    "receivables": {
        "overdue_total": 16700.50,  # 12500.00 + 4200.50
        "overdue_parties": ["Sharma Traders", "Patel Stores"],
        "paid_party": "Mehta Paid Co",
    },
    "pharmacy": {
        "soon_30": ["Fresh Apples (kg)", "Sparkling Water Pack of 12"],
        "later_batch": "MLK-9",
        "soon_batch": "APL-1",
    },
    "movers": {
        "dead_60": ["Pro Laptops 15-inch"],
        "sold_recently": ["Fresh Apples (kg)", "Organic Whole Milk 1L"],
        "sold_40d": ["Sparkling Water Pack of 12"],
    },
    "margins": {
        "low_margin_name": "Thin Margin Syrup",
        "missing_cost_name": "Mystery Widget",
        "thin_margin_pct": 8.0,  # (10.00 - 9.20) / 10.00
        "thin_unit_margin": 0.80,
    },
}


def catalog(name: str) -> List[Dict[str, Any]]:
    if name not in CATALOGS:
        raise KeyError(f"unknown catalog {name!r}; have {sorted(CATALOGS)}")
    return [dict(p) for p in CATALOGS[name]]


def truth(name: str) -> Dict[str, Any]:
    return GROUND_TRUTH[name]
