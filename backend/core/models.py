import uuid

from django.db import models


class BaseModel(models.Model):
    """UUID primary key + timestamps.

    UUIDs let the mobile app create records offline (it generates the id) and
    retry uploads safely: posting the same id twice is detected, never duplicated.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)
    updated_at = models.DateTimeField(auto_now=True, db_index=True)

    class Meta:
        abstract = True
        ordering = ["-created_at"]
