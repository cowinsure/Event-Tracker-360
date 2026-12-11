from decimal import Decimal

from django.conf import settings
from django.core.validators import MinValueValidator
from django.db import models
from django.utils import timezone

from core.choices import Visibility
from core.models import BaseModel
from core.utils import make_thumbnail


class WorkStatus(models.TextChoices):
    NOT_STARTED = "not_started", "Not started"
    IN_PROGRESS = "in_progress", "In progress"
    SUBMITTED = "submitted", "Awaiting approval"
    COMPLETED = "completed", "Completed"


class Flag(models.TextChoices):
    NONE = "", "None"
    WARNING = "warning", "Warning"
    DANGER = "danger", "Danger"
    HIGH_PRIORITY = "high_priority", "High priority"


def design_image_path(instance, filename):
    return f"projects/{instance.project_id}/items/{instance.id}/{filename}"


class Item(BaseModel):
    """A unit of work. A master item (parent=None) may hold sub-items; sub-items cannot nest.

    Progress rules (see services.recalculate_progress):
    - a leaf counts 100% approved only when COMPLETED (approved by a team leader);
    - a master with active sub-items takes the weighted average of them and its
      status is derived from them;
    - inactive items are left out of every roll-up but never deleted.
    """

    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="+")
    project = models.ForeignKey("projects.Project", on_delete=models.CASCADE, related_name="items")
    parent = models.ForeignKey("self", null=True, blank=True, on_delete=models.CASCADE, related_name="children")

    name = models.CharField(max_length=200)
    scope = models.TextField(blank=True)
    description = models.TextField(blank=True)
    design_image = models.ImageField(upload_to=design_image_path, blank=True)
    estimated_hours = models.DecimalField(max_digits=7, decimal_places=2, null=True, blank=True)
    placement = models.CharField(max_length=200, blank=True, help_text="Zone, hall, stall no. or position")
    quantity = models.DecimalField(max_digits=12, decimal_places=2, default=1)
    unit = models.CharField(max_length=30, default="pcs", help_text="pcs, sqft, rft, set, lot ...")
    weight = models.DecimalField(
        max_digits=7, decimal_places=2, default=1, validators=[MinValueValidator(Decimal("0.01"))],
        help_text="Share of the parent's (or project's) progress. Equal by default.",
    )
    cost = models.DecimalField(max_digits=14, decimal_places=2, null=True, blank=True)
    directions = models.TextField(blank=True, help_text="Standing directions for the field team")
    sort_order = models.PositiveIntegerField(default=0)

    work_status = models.CharField(max_length=20, choices=WorkStatus.choices, default=WorkStatus.NOT_STARTED)
    flag = models.CharField(max_length=20, choices=Flag.choices, default=Flag.NONE, blank=True)
    flag_note = models.CharField(max_length=255, blank=True)
    flagged_at = models.DateTimeField(null=True, blank=True)
    flagged_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )

    is_active = models.BooleanField(default=True)
    disabled_reason = models.TextField(blank=True)
    disabled_at = models.DateTimeField(null=True, blank=True)
    disabled_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )

    reported_progress = models.DecimalField(max_digits=5, decimal_places=2, default=0)
    approved_progress = models.DecimalField(max_digits=5, decimal_places=2, default=0)
    last_update_at = models.DateTimeField(null=True, blank=True)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )

    class Meta:
        ordering = ["sort_order", "created_at"]
        indexes = [
            models.Index(fields=["project", "parent"]),
            models.Index(fields=["project", "updated_at"]),
        ]

    def __str__(self):
        return self.name


class ApprovalState(models.TextChoices):
    NOT_REQUIRED = "not_required", "Not required"
    PENDING = "pending", "Pending"
    APPROVED = "approved", "Approved"
    REJECTED = "rejected", "Rejected"
    SUPERSEDED = "superseded", "Superseded"


class ProgressUpdate(BaseModel):
    """A field post: photos + remark, optionally changing the item's status."""

    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="+")
    project = models.ForeignKey("projects.Project", on_delete=models.CASCADE, related_name="updates")
    item = models.ForeignKey(Item, on_delete=models.CASCADE, related_name="updates")
    author = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name="progress_updates")
    remark = models.TextField(blank=True)
    status_from = models.CharField(max_length=20, choices=WorkStatus.choices, blank=True)
    status_to = models.CharField(max_length=20, choices=WorkStatus.choices, blank=True)
    approval_state = models.CharField(
        max_length=20, choices=ApprovalState.choices, default=ApprovalState.NOT_REQUIRED, db_index=True
    )
    reviewed_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )
    reviewed_at = models.DateTimeField(null=True, blank=True)
    review_note = models.TextField(blank=True)
    visibility = models.CharField(max_length=10, choices=Visibility.choices, default=Visibility.SHARED)
    captured_at = models.DateTimeField(null=True, blank=True, help_text="Device time when the photos were taken")
    latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["project", "-created_at"]),
            models.Index(fields=["item", "-created_at"]),
        ]

    def __str__(self):
        return f"Update on {self.item_id} by {self.author_id}"


def photo_path(instance, filename):
    day = timezone.now().strftime("%Y/%m/%d")
    return f"projects/{instance.update.project_id}/updates/{day}/{instance.id}.jpg"


def thumb_path(instance, filename):
    day = timezone.now().strftime("%Y/%m/%d")
    return f"projects/{instance.update.project_id}/updates/{day}/{instance.id}_thumb.jpg"


class UpdatePhoto(BaseModel):
    update = models.ForeignKey(ProgressUpdate, on_delete=models.CASCADE, related_name="photos")
    image = models.ImageField(upload_to=photo_path, width_field="width", height_field="height")
    thumbnail = models.ImageField(upload_to=thumb_path, blank=True)
    width = models.PositiveIntegerField(null=True, blank=True)
    height = models.PositiveIntegerField(null=True, blank=True)
    captured_in_app = models.BooleanField(
        default=False, help_text="False = picked from the gallery, so the capture time is not verified"
    )
    captured_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["created_at"]

    def save(self, *args, **kwargs):
        if self.image and not self.thumbnail:
            content, _ = make_thumbnail(self.image.file, settings.TRACKER["THUMBNAIL_SIZE"])
            self.thumbnail.save("thumb.jpg", content, save=False)
        super().save(*args, **kwargs)


class CommentKind(models.TextChoices):
    COMMENT = "comment", "Comment"
    SUGGESTION = "suggestion", "Suggestion"
    DIRECTION = "direction", "Direction"


class Comment(BaseModel):
    """Feedback on a project, an item, or one timeline post."""

    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="+")
    project = models.ForeignKey("projects.Project", on_delete=models.CASCADE, related_name="comments")
    item = models.ForeignKey(Item, null=True, blank=True, on_delete=models.CASCADE, related_name="comments")
    update = models.ForeignKey(
        ProgressUpdate, null=True, blank=True, on_delete=models.CASCADE, related_name="comments"
    )
    author = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name="comments")
    kind = models.CharField(max_length=20, choices=CommentKind.choices, default=CommentKind.COMMENT)
    body = models.TextField()
    visibility = models.CharField(max_length=10, choices=Visibility.choices, default=Visibility.SHARED)
    mentions = models.ManyToManyField(settings.AUTH_USER_MODEL, blank=True, related_name="mentioned_in")

    class Meta:
        ordering = ["created_at"]
        indexes = [models.Index(fields=["project", "-created_at"])]


class Verb(models.TextChoices):
    PROJECT_CREATED = "project_created", "Project created"
    PROJECT_UPDATED = "project_updated", "Project updated"
    MEMBER_ADDED = "member_added", "Member added"
    MEMBER_DISABLED = "member_disabled", "Member disabled"
    ITEM_CREATED = "item_created", "Item added"
    ITEM_UPDATED = "item_updated", "Item edited"
    ITEM_DEACTIVATED = "item_deactivated", "Item disabled"
    ITEM_ACTIVATED = "item_activated", "Item re-enabled"
    ITEM_FLAGGED = "item_flagged", "Item flagged"
    UPDATE_POSTED = "update_posted", "Progress posted"
    STATUS_CHANGED = "status_changed", "Status changed"
    COMPLETION_SUBMITTED = "completion_submitted", "Completion submitted"
    COMPLETION_APPROVED = "completion_approved", "Completion approved"
    COMPLETION_REJECTED = "completion_rejected", "Completion rejected"
    STATUS_REVERSED = "status_reversed", "Completion reversed"
    COMMENT_ADDED = "comment_added", "Comment"


class ActivityLog(BaseModel):
    """Append-only event stream. Every timeline in the app reads from here."""

    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="+")
    project = models.ForeignKey("projects.Project", on_delete=models.CASCADE, related_name="activity")
    item = models.ForeignKey(Item, null=True, blank=True, on_delete=models.CASCADE, related_name="activity")
    update = models.ForeignKey(ProgressUpdate, null=True, blank=True, on_delete=models.CASCADE, related_name="+")
    comment = models.ForeignKey(Comment, null=True, blank=True, on_delete=models.CASCADE, related_name="+")
    actor = models.ForeignKey(settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+")
    verb = models.CharField(max_length=40, choices=Verb.choices)
    summary = models.CharField(max_length=500)
    data = models.JSONField(default=dict, blank=True)
    visibility = models.CharField(max_length=10, choices=Visibility.choices, default=Visibility.SHARED)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["project", "-created_at"]),
            models.Index(fields=["item", "-created_at"]),
        ]

    def __str__(self):
        return self.summary
