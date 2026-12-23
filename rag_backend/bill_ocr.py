"""Supplier-bill OCR via Gemini Flash-Lite.

The extractor is injectable so unit tests never need a network or an API key.
A missing key, a timeout, or a blurry photo is a typed error — never a guessed
bill and never a write.
"""

from __future__ import annotations

import base64
import json
import logging
import math
import os
import re
from typing import Any, Callable, Dict, List, Optional

logger = logging.getLogger(__name__)

MAX_UPLOAD_BYTES = 8 * 1024 * 1024
MAX_BASE64_CHARS = ((MAX_UPLOAD_BYTES + 2) // 3) * 4 + 256
ALLOWED_MIME = {
    "image/jpeg": "image/jpeg",
    "image/jpg": "image/jpeg",
    "image/png": "image/png",
    "image/webp": "image/webp",
    "image/heic": "image/heic",
    "image/heif": "image/heif",
    "application/pdf": "application/pdf",
}
EXT_MIME = {
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".png": "image/png",
    ".webp": "image/webp",
    ".heic": "image/heic",
    ".heif": "image/heif",
    ".pdf": "application/pdf",
}

OCR_MODEL = os.environ.get("BILL_OCR_MODEL", "gemini-3.5-flash-lite")
OCR_TIMEOUT_SECONDS = float(os.environ.get("BILL_OCR_TIMEOUT_SECONDS", "45"))
LOW_CONFIDENCE = 0.7

Extractor = Callable[[bytes, str], Dict[str, Any]]
_extractor: Optional[Extractor] = None

_HEIF_BRANDS = {b"heic", b"heix", b"hevc", b"hevx", b"mif1", b"msf1", b"heis", b"hevm"}

EXTRACT_PROMPT = """You are reading a supplier bill / purchase invoice for an Indian shop.
Return ONLY a JSON object with this shape, no markdown:
{
  "supplier_name": string,
  "bill_number": string,
  "bill_date": string,
  "total_amount": number,
  "readable": boolean,
  "unreadable_reason": string,
  "line_items": [
    {
      "raw_name": string,
      "qty": number,
      "unit": string,
      "buy_rate": number,
      "confidence": number,
      "qty_confidence": number,
      "rate_confidence": number
    }
  ]
}
Rules:
- confidence fields are 0 to 1.
- If the photo is blurry, cropped, or not a bill, set readable=false and explain why.
- qty is the billed quantity. buy_rate is the unit purchase price in rupees.
- Do not invent line items that are not on the bill.
- bill_date as YYYY-MM-DD when you can read it, otherwise the raw text.
"""


class BillOcrError(Exception):
    def __init__(self, code: str, message: str, status_code: int = 422):
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code


def set_extractor(fn: Optional[Extractor]) -> None:
    """Install a fake extractor for tests. Pass None to restore Gemini."""
    global _extractor
    _extractor = fn


def _sniff_magic(data: bytes) -> Optional[str]:
    if data.startswith(b"%PDF"):
        return "application/pdf"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if len(data) >= 12 and data[4:8] == b"ftyp" and data[8:12] in _HEIF_BRANDS:
        return "image/heif" if data[8:12] in {b"mif1", b"msf1"} else "image/heic"
    return None


def sniff_mime(data: bytes, declared: str = "", filename: str = "") -> str:
    declared_norm = (declared or "").split(";")[0].strip().lower()
    sniffed = _sniff_magic(data)
    if sniffed is None:
        raise BillOcrError(
            "unsupported_type",
            "Upload a photo (JPEG, PNG, WEBP, HEIC) or a PDF of the supplier bill.",
            415,
        )
    if declared_norm in ALLOWED_MIME:
        allowed_declared = ALLOWED_MIME[declared_norm]
        heif_pair = {"image/heic", "image/heif"}
        if allowed_declared != sniffed and not (
            allowed_declared in heif_pair and sniffed in heif_pair
        ):
            raise BillOcrError(
                "mime_mismatch",
                "The uploaded file contents do not match its declared file type.",
                415,
            )
    return sniffed


def validate_upload(data: bytes, mime: str = "", filename: str = "") -> str:
    if not data:
        raise BillOcrError("empty_file", "The uploaded bill file is empty.", 400)
    if len(data) > MAX_UPLOAD_BYTES:
        raise BillOcrError(
            "file_too_large",
            f"Bill files must be under {MAX_UPLOAD_BYTES // (1024 * 1024)} MB.",
            413,
        )
    return sniff_mime(data, mime, filename)


def decode_base64_payload(raw: str) -> bytes:
    text = (raw or "").strip()
    if not text:
        raise BillOcrError("empty_file", "The uploaded bill file is empty.", 400)
    if "," in text and text.lower().startswith("data:"):
        text = text.split(",", 1)[1]
    compact = "".join(text.split())
    if not compact:
        raise BillOcrError("empty_file", "The uploaded bill file is empty.", 400)
    if len(compact) > MAX_BASE64_CHARS:
        raise BillOcrError(
            "file_too_large",
            f"Bill files must be under {MAX_UPLOAD_BYTES // (1024 * 1024)} MB.",
            413,
        )
    try:
        return base64.b64decode(compact, validate=True)
    except Exception as exc:
        raise BillOcrError(
            "invalid_base64",
            "The bill payload was not valid base64.",
            400,
        ) from exc


def _as_float(value: Any, default: float = 0.0) -> float:
    try:
        if value is None or isinstance(value, bool):
            return default
        n = float(value)
        return n if math.isfinite(n) else default
    except (TypeError, ValueError, OverflowError):
        return default


def _as_confidence(value: Any, default: float = 0.85) -> float:
    if value is None:
        return max(0.0, min(1.0, default))
    if isinstance(value, bool):
        return 0.0
    try:
        n = float(value)
    except (TypeError, ValueError, OverflowError):
        return max(0.0, min(1.0, default))
    if not math.isfinite(n):
        return 0.0
    if n > 1:
        n = n / 100.0
    return max(0.0, min(1.0, n))


def _parse_model_json(text: str) -> Dict[str, Any]:
    raw = (text or "").strip()
    if raw.startswith("```"):
        raw = re.sub(r"^```(?:json)?", "", raw).strip()
        raw = re.sub(r"```$", "", raw).strip()
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, dict):
            return parsed
    except json.JSONDecodeError:
        pass
    start = raw.find("{")
    if start == -1:
        raise BillOcrError(
            "unreadable",
            "Could not read this bill. Try a sharper photo or a PDF export.",
        )
    try:
        parsed, _ = json.JSONDecoder().raw_decode(raw, start)
    except json.JSONDecodeError as exc:
        raise BillOcrError(
            "unreadable",
            "Could not read this bill. Try a sharper photo or a PDF export.",
        ) from exc
    if not isinstance(parsed, dict):
        raise BillOcrError(
            "unreadable",
            "Could not read this bill. Try a sharper photo or a PDF export.",
        )
    return parsed


def normalize_extraction(payload: Dict[str, Any]) -> Dict[str, Any]:
    if payload.get("readable") is False:
        reason = str(payload.get("unreadable_reason") or "").strip()
        raise BillOcrError(
            "unreadable",
            reason
            or "This bill is too blurry or incomplete to read. Try another photo.",
        )

    lines_in = payload.get("line_items") or payload.get("items") or []
    if not isinstance(lines_in, list):
        lines_in = []

    lines: List[Dict[str, Any]] = []
    for item in lines_in:
        if not isinstance(item, dict):
            continue
        name = str(item.get("raw_name") or item.get("name") or "").strip()
        if not name:
            continue
        qty = max(0.0, _as_float(item.get("qty") if item.get("qty") is not None else item.get("quantity"), 0.0))
        rate = _as_float(
            item.get("buy_rate")
            if item.get("buy_rate") is not None
            else item.get("rate") if item.get("rate") is not None else item.get("price"),
            0.0,
        )
        conf = _as_confidence(item.get("confidence"), 0.85)
        qty_conf = _as_confidence(item.get("qty_confidence"), conf)
        rate_conf = _as_confidence(item.get("rate_confidence"), conf)
        lines.append(
            {
                "raw_name": name,
                "qty": qty,
                "unit": str(item.get("unit") or "pcs").strip() or "pcs",
                "buy_rate": max(0.0, rate),
                "confidence": conf,
                "qty_confidence": qty_conf,
                "rate_confidence": rate_conf,
            }
        )

    if not lines:
        raise BillOcrError(
            "unreadable",
            "No line items could be read from this bill. Try a sharper photo.",
        )

    return {
        "supplier_name": str(payload.get("supplier_name") or "").strip(),
        "bill_number": str(payload.get("bill_number") or payload.get("invoice_number") or "").strip(),
        "bill_date": str(payload.get("bill_date") or payload.get("date") or "").strip(),
        "total_amount": max(0.0, _as_float(payload.get("total_amount") or payload.get("total"), 0.0)),
        "line_items": lines,
    }


def _classify_provider_error(exc: Exception) -> BillOcrError:
    status = getattr(exc, "status_code", None) or getattr(exc, "code", None)
    msg = str(exc).lower()
    exc_name = type(exc).__name__.lower()
    if status == 429 or any(k in msg for k in ("429", "resource_exhausted", "quota", "rate limit", "too many requests")):
        return BillOcrError(
            "rate_limited",
            "Bill scanning is temporarily rate-limited. Please retry in a moment.",
            429,
        )
    if isinstance(exc, TimeoutError) or status == 504 or any(
        k in msg or k in exc_name for k in ("timeout", "timed out", "deadline")
    ):
        return BillOcrError(
            "ocr_timeout",
            "Bill scanning timed out. Please try again with a smaller or clearer image.",
            504,
        )
    if status in (401, 403, 500, 502, 503) or any(
        k in msg
        for k in (
            "api_key", "api key", "unauthenticated", "permission", "credentials",
            "defaultcredentials", "unavailable", "internal error", "not found",
        )
    ):
        return BillOcrError(
            "model_unavailable",
            "Bill scanning is temporarily unavailable. Please try again shortly.",
            503,
        )
    return BillOcrError(
        "model_unavailable",
        "Bill scanning failed to reach the OCR service. Please try again.",
        503,
    )


def _gemini_extract(data: bytes, mime: str) -> Dict[str, Any]:
    from llm import _gemini_key

    key = _gemini_key()
    if not key and os.environ.get("OFFLINE_MODE") == "1":
        raise BillOcrError(
            "model_unavailable",
            "Bill scanning needs the reasoning model, which is not configured.",
            503,
        )

    try:
        from langchain_google_genai import ChatGoogleGenerativeAI
        from langchain_core.messages import HumanMessage
    except Exception as exc:
        raise BillOcrError(
            "model_unavailable",
            "Bill scanning is not available on this server.",
            503,
        ) from exc

    kwargs: Dict[str, Any] = {
        "model": OCR_MODEL,
        "temperature": 0,
        "timeout": OCR_TIMEOUT_SECONDS,
    }
    if key:
        kwargs["google_api_key"] = key
    elif os.environ.get("OFFLINE_MODE") != "1":
        kwargs["vertexai"] = True
        kwargs["project"] = os.environ.get("GCP_PROJECT", "stockmanagement-27af8")
        kwargs["location"] = os.environ.get("GCP_LOCATION", "asia-south1")
    else:
        raise BillOcrError(
            "model_unavailable",
            "Bill scanning needs the reasoning model, which is not configured.",
            503,
        )

    b64 = base64.b64encode(data).decode("ascii")
    media: Dict[str, Any]
    if mime == "application/pdf":
        media = {"type": "media", "mime_type": mime, "data": b64}
    else:
        media = {
            "type": "image_url",
            "image_url": {"url": f"data:{mime};base64,{b64}"},
        }

    try:
        client = ChatGoogleGenerativeAI(**kwargs)
        response = client.invoke(
            [HumanMessage(content=[{"type": "text", "text": EXTRACT_PROMPT}, media])]
        )
    except BillOcrError:
        raise
    except Exception as exc:
        logger.warning("bill_ocr provider failure (%s): %s", type(exc).__name__, str(exc)[:300])
        raise _classify_provider_error(exc) from exc

    content = getattr(response, "content", response)
    if isinstance(content, list):
        text = "".join(
            part.get("text", "") if isinstance(part, dict) else str(part)
            for part in content
        )
    else:
        text = str(content or "")
    return _parse_model_json(text)


def extract_bill(data: bytes, mime: str = "", filename: str = "") -> Dict[str, Any]:
    mime = validate_upload(data, mime, filename)
    raw = _extractor(data, mime) if _extractor is not None else _gemini_extract(data, mime)
    if not isinstance(raw, dict):
        raise BillOcrError(
            "unreadable",
            "Could not read this bill. Try a sharper photo or a PDF export.",
        )
    return normalize_extraction(raw)
