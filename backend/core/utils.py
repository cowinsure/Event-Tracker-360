import re
from io import BytesIO

from django.core.files.base import ContentFile
from PIL import Image, ImageOps

_PHONE_STRIP = re.compile(r"[\s\-().]")


def normalize_phone(phone: str) -> str:
    """Strip formatting so '+880 1711-000000' and '+8801711000000' match."""
    phone = _PHONE_STRIP.sub("", (phone or "").strip())
    if phone.startswith("00"):
        phone = "+" + phone[2:]
    return phone


def make_thumbnail(file, size=(480, 480)):
    """Return (ContentFile jpeg thumbnail, (width, height) of the original)."""
    file.seek(0)
    with Image.open(file) as img:
        img = ImageOps.exif_transpose(img)
        original_size = img.size
        img.thumbnail(size)
        if img.mode not in ("RGB", "L"):
            img = img.convert("RGB")
        buf = BytesIO()
        img.save(buf, format="JPEG", quality=80, optimize=True)
    file.seek(0)
    return ContentFile(buf.getvalue()), original_size
