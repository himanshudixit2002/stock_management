"""The four routes that take pictures: a supplier's bill, and the shelves of a shop.

Scanning proposes and never writes. The only route here that touches stock is
`/api/bills/commit`, with what the shopkeeper has seen and confirmed.
"""

from __future__ import annotations

import asyncio
import json
from concurrent.futures import ThreadPoolExecutor
from contextvars import copy_context
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field
from starlette.exceptions import HTTPException as RefusedByStarlette

import auth
import bill_reader
import bills
import shop_scan
from bill_reader import MAX_FILES, MAX_TOTAL_BYTES, BillError, Page

router = APIRouter()


def _http(exc: Any) -> HTTPException:
    """A [BillError] or [shop_scan.ShopScanError] in the shape every app knows."""
    return HTTPException(status_code=exc.status_code, detail={"error": exc.code, "message": exc.message})


# ---------------------------------------------------------------------------
# A supplier's bill
# ---------------------------------------------------------------------------


class BillCandidateModel(BaseModel):
    product_id: str
    barcode: str = ""
    name: str
    current_stock: int = 0
    unit: str = "pcs"
    cost_price: float = 0.0
    score: float = 0.0
    location: str = ""
    # The row as stock of this product. Another product may come in other boxes.
    qty: Optional[float] = None
    buy_rate: Optional[float] = None
    note: str = ""


class BillNewItemModel(BaseModel):
    name: str
    qty: float = 0
    unit: str = "pcs"
    buy_rate: float = 0.0


class BillScanLineModel(BaseModel):
    line_id: str
    raw_name: str
    # In the unit the product is kept in, free goods included; the price for one of them.
    qty: float = 0
    unit: str = "pcs"
    buy_rate: float = 0.0
    confidence: float = 0.0
    qty_confidence: float = 0.0
    rate_confidence: float = 0.0
    # The sums on the bill could not confirm the number.
    low_confidence_qty: bool = False
    low_confidence_rate: bool = False
    status: str
    matched_product: Optional[BillCandidateModel] = None
    candidates: List[BillCandidateModel] = []
    new_item: Optional[BillNewItemModel] = None
    before_stock: Optional[int] = None
    after_stock: Optional[int] = None
    checked: bool = True
    # As printed on the bill: "2 BOX", and pieces beside the boxes, and what came free.
    said_qty: Optional[float] = None
    said_unit: Optional[str] = None
    loose_qty: Optional[float] = None
    free_qty: Optional[float] = None
    pack: Optional[str] = None
    mrp: Optional[float] = None
    rate: Optional[float] = None
    gst_percent: Optional[float] = None
    amount: Optional[float] = None
    batch: Optional[str] = None
    expiry: Optional[str] = None
    note: str = ""


class BillScanResponse(BaseModel):
    supplier_name: str = ""
    bill_number: str = ""
    bill_date: str = ""
    total_amount: float = 0.0
    line_count: int = 0
    lines: List[BillScanLineModel] = []
    mime_type: str = ""
    wrote: bool = False
    pages: int = 1
    supplier_gstin: str = ""
    supplier_phone: str = ""
    gst_total: Optional[float] = None
    # None when the bill prints no total to check with.
    adds_up: Optional[bool] = None
    check_note: str = ""
    # Whether the buying prices here have GST in them. None when the bill has no GST.
    gst_in_price: Optional[bool] = None
    # The day this bill was added already, like 2026-12-18.
    already_added: Optional[str] = None


class BillCommitLine(BaseModel):
    line_id: Optional[str] = None
    checked: bool = True
    status: str = "matched"
    product_id: Optional[str] = None
    barcode: Optional[str] = None
    create_new: bool = False
    name: Optional[str] = None
    raw_name: Optional[str] = None
    qty: float = 0
    unit: str = ""
    buy_rate: float = 0.0
    location: Optional[str] = None


class BillCommitRequest(BaseModel):
    supplier_name: Optional[str] = ""
    # The supplier as printed, when the owner wrote another name.
    printed_supplier: Optional[str] = ""
    bill_number: Optional[str] = ""
    bill_date: Optional[str] = ""
    lines: List[BillCommitLine]
    idempotency_key: Optional[str] = None


class BillNameModel(BaseModel):
    printed: str = Field(max_length=300)
    product_id: str = Field(max_length=200)


class BillNamesRequest(BaseModel):
    supplier: str = Field(default="", max_length=300)
    names: List[BillNameModel] = Field(default_factory=list, max_length=bills.MAX_BILL_LINES)


class BillCommitResultLine(BaseModel):
    kind: str
    product_id: Optional[str] = None
    product_name: Optional[str] = None
    barcode: Optional[str] = None
    old_stock: Optional[int] = None
    new_stock: Optional[int] = None
    quantity: Optional[int] = None
    buy_rate: Optional[float] = None
    cost_price: Optional[float] = None


class BillCommitResponse(BaseModel):
    success: bool
    added: int = 0
    supplier_name: str = ""
    bill_number: str = ""
    results: List[BillCommitResultLine] = []
    message: str = ""
    error: Optional[str] = None


async def _body(request: Request, most: int, too_large: Exception) -> bytes:
    """The body, read only as far as [most] allows."""
    declared = request.headers.get("content-length") or ""
    if declared.isdigit() and int(declared) > most:
        raise too_large
    raw = bytearray()
    async for chunk in request.stream():
        if len(raw) + len(chunk) > most:
            raise too_large
        raw.extend(chunk)
    return bytes(raw)


def _all_too_large() -> BillError:
    return BillError("file_too_large", "These photos are too large together. Send fewer pages.", 413)


def _too_many() -> BillError:
    return BillError("too_many_files", f"Send at most {MAX_FILES} pages at a time.", 400)


async def _uploaded(request: Request) -> List[Page]:
    """The pages of a multipart request: "file", once for each page."""
    declared = request.headers.get("content-length") or ""
    if declared.isdigit() and int(declared) > MAX_TOTAL_BYTES + 256 * 1024:
        raise _all_too_large()
    try:
        form = await request.form(max_files=MAX_FILES + 1)
    except RefusedByStarlette as exc:
        raise _too_many() from exc
    try:
        files = [f for key in ("file", "files", "bill") for f in form.getlist(key) if hasattr(f, "read")]
        if len(files) > MAX_FILES:
            raise _too_many()
        # One byte more than is allowed is enough to know that it is too large.
        return [bill_reader.page(await f.read(bill_reader.MAX_UPLOAD_BYTES + 1), f.content_type or "") for f in files]
    finally:
        await form.close()


async def _sent_as_json(request: Request) -> List[Page]:
    """The pages of a JSON request: "files", or the single "file_base64" that older apps send."""
    raw = await _body(request, MAX_TOTAL_BYTES // 3 * 4 + 64 * 1024, _all_too_large())
    try:
        body = json.loads(raw)
    except ValueError:
        body = None
    if not isinstance(body, dict):
        raise BillError("invalid_body", "Send a photo or PDF of the bill.", 400)
    files = body["files"] if isinstance(body.get("files"), list) else [body]
    if len(files) > MAX_FILES:
        raise _too_many()
    pages = []
    for file in files:
        file = file if isinstance(file, dict) else {"data": file}
        data = file.get("file_base64") or file.get("image_base64") or file.get("data")
        pages.append(bill_reader.page(bill_reader.from_base64(data), str(file.get("mime_type") or "")))
    return pages


# A photo can take a minute, and there is one machine. These wait for each other, and
# nobody's question waits for them.
_LOOKING = ThreadPoolExecutor(max_workers=6, thread_name_prefix="photos")


async def _looked_at(look: Any, *given: Any) -> Any:
    # With what is known about this request: a bare thread would not know whom to count it for.
    return await asyncio.get_running_loop().run_in_executor(_LOOKING, copy_context().run, look, *given)


@router.post("/api/bills/scan", response_model=BillScanResponse)
async def scan_supplier_bill(
    request: Request,
    company_id: str = Depends(auth.require_permission("canStockIn")),
):
    """Reads a supplier's bill, one page or several, and matches its rows. Never writes stock."""
    auth.rate_limit(company_id)
    try:
        multipart = "multipart/form-data" in (request.headers.get("content-type") or "").lower()
        pages = await (_uploaded(request) if multipart else _sent_as_json(request))
        if not pages:
            raise BillError("empty_file", "Attach a photo or PDF of the bill.", 400)
        return await _looked_at(bills.scan_bill, company_id, pages)
    except BillError as exc:
        raise _http(exc) from exc


@router.post("/api/bills/commit", response_model=BillCommitResponse)
async def commit_supplier_bill(
    body: BillCommitRequest,
    request: Request,
    company_id: str = Depends(auth.require_permission("canStockIn")),
):
    """Writes the confirmed rows of a bill to the stock. Scanning never calls this."""
    auth.rate_limit(company_id)
    principal = getattr(request.state, "principal", None)
    outcome = await asyncio.to_thread(
        bills.commit_bill,
        company_id,
        body.model_dump(),
        can_add_products=bool(principal and principal.has("canAddProducts")),
        can_edit_products=bool(principal and principal.has("canEditProducts")),
    )
    if not outcome.get("success"):
        status = int(outcome.get("status_code") or (403 if outcome.get("error") == "permission_denied" else 400))
        detail: Dict[str, Any] = {
            "error": outcome.get("error") or "commit_failed",
            "message": outcome.get("message") or "Could not add this bill to stock.",
        }
        if "results" in outcome:
            detail["results"] = outcome.get("results") or []
        if "added" in outcome:
            detail["added"] = outcome.get("added") or 0
        raise HTTPException(status_code=status, detail=detail)
    return BillCommitResponse(**outcome)


@router.post("/api/bills/names")
async def keep_bill_names(
    body: BillNamesRequest,
    company_id: str = Depends(auth.require_permission("canStockIn")),
) -> Dict[str, int]:
    """The app puts a delivery in by itself now. What this supplier calls things is still learned here."""
    auth.rate_limit(company_id)
    names = [(n.printed, n.product_id) for n in body.names]
    return {"kept": await asyncio.to_thread(bills.keep_names, company_id, body.supplier, names)}


# ---------------------------------------------------------------------------
# Shop scan: products from photos of the shelves. Proposes only, never writes
# ---------------------------------------------------------------------------


class ScannedGstModel(BaseModel):
    hsn: str
    rate: Optional[float] = None
    label: str = ""


class ScannedProductModel(BaseModel):
    photo: int = -1
    box: Optional[List[float]] = None
    name: str
    name_clear: bool = False
    brand: str = ""
    size: str = ""
    category: str = ""
    unit: str = ""
    visible: int = 0
    mrp: Optional[float] = None
    mrp_text: str = ""
    barcode: str = ""
    price: Optional[float] = None
    price_sure: bool = False
    cost: Optional[float] = None
    cost_sure: bool = False
    quantity: Optional[int] = None
    quantity_sure: bool = False
    said: str = ""
    gst: Optional[ScannedGstModel] = None


class ShopScanResponse(BaseModel):
    items: List[ScannedProductModel] = []
    heard: str = ""
    problem: str = ""
    photos_left: int = 0
    monthly_photos: int = 0


class ShopScanAllowanceResponse(BaseModel):
    photos_left: int = 0
    monthly_photos: int = 0


@router.post("/api/products/scan", response_model=ShopScanResponse)
async def scan_shop(
    request: Request,
    company_id: str = Depends(auth.require_permission("canAddProducts")),
):
    """Proposes products from photos of the shelves and a recording. Writes no products."""
    auth.rate_limit(company_id)
    too_large = shop_scan.ShopScanError("file_too_large", "Those photos are too large. Send fewer at a time.", 413)
    try:
        raw = await _body(request, shop_scan.MAX_BODY_BYTES, too_large)
        try:
            body = json.loads(raw)
        except ValueError:
            body = None
        if not isinstance(body, dict):
            raise shop_scan.ShopScanError("invalid_body", "Those photos did not arrive. Please try again.", 400)
        return await _looked_at(shop_scan.scan, company_id, body)
    except shop_scan.ShopScanError as exc:
        raise _http(exc) from exc


@router.get("/api/products/scan/allowance", response_model=ShopScanAllowanceResponse)
async def shop_scan_allowance(
    company_id: str = Depends(auth.require_permission("canAddProducts")),
):
    """How many photos this shop can still have read this month."""
    try:
        left = await asyncio.to_thread(shop_scan.photos_left, company_id)
    except Exception as exc:
        raise _http(shop_scan.ShopScanError("unavailable", "Reading photos is not available right now.", 503)) from exc
    return {"photos_left": left, "monthly_photos": shop_scan.MONTHLY_PHOTOS}
