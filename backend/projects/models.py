from django.conf import settings
from django.db import models

from core.choices import Role
from core.models import BaseModel


class ProjectStatus(models.TextChoices):
    DRAFT = "draft", "Draft"
    ACTIVE = "active", "Active"
    ON_HOLD = "on_hold", "On hold"
    COMPLETED = "completed", "Completed"
    CANCELLED = "cancelled", "Cancelled"


class Project(BaseModel):
    """One contracted job (created after client agreement)."""

    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="projects")
    name = models.CharField(max_length=200)
    code = models.CharField(max_length=50, blank=True)
    description = models.TextField(blank=True)
    status = models.CharField(max_length=20, choices=ProjectStatus.choices, default=ProjectStatus.DRAFT)
    client_organization = models.ForeignKey(
        "directory.Organization", null=True, blank=True, on_delete=models.SET_NULL, related_name="client_projects"
    )
    organizer_organization = models.ForeignKey(
        "directory.Organization", null=True, blank=True, on_delete=models.SET_NULL, related_name="organized_projects"
    )
    venue_name = models.CharField(max_length=200, blank=True)
    venue_address = models.TextField(blank=True)
    venue_latitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    venue_longitude = models.DecimalField(max_digits=9, decimal_places=6, null=True, blank=True)
    venue_access_notes = models.TextField(blank=True, help_text="Access hours, gates, passes")
    timezone = models.CharField(max_length=50, default="UTC", help_text="IANA name of the venue's time zone")
    start_at = models.DateTimeField(null=True, blank=True)
    end_at = models.DateTimeField(null=True, blank=True)
    budget = models.DecimalField(max_digits=14, decimal_places=2, null=True, blank=True)
    cover_image = models.ImageField(upload_to="projects/covers/", blank=True)
    # Cached roll-ups, recalculated by tracking.services.recalculate_progress
    reported_progress = models.DecimalField(max_digits=5, decimal_places=2, default=0)
    approved_progress = models.DecimalField(max_digits=5, decimal_places=2, default=0)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )

    class Meta:
        ordering = ["-start_at", "-created_at"]
        indexes = [models.Index(fields=["tenant", "status"])]

    def __str__(self):
        return self.name


class ProjectRole(models.TextChoices):
    TEAM_LEADER = Role.TEAM_LEADER, "Team leader"
    FIELD_AGENT = Role.FIELD_AGENT, "Field agent (BP)"
    CLIENT = Role.CLIENT, "Client"
    ORGANIZER = Role.ORGANIZER, "Event organizer"


class ProjectMembership(BaseModel):
    """Who can open a project, and as what. Tenant owners/admins need none."""

    project = models.ForeignKey(Project, on_delete=models.CASCADE, related_name="memberships")
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="project_memberships")
    role = models.CharField(max_length=20, choices=ProjectRole.choices)
    is_active = models.BooleanField(default=True)
    disabled_reason = models.TextField(blank=True)
    added_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )

    class Meta:
        ordering = ["role", "user__full_name"]
        constraints = [models.UniqueConstraint(fields=["project", "user"], name="uniq_project_user")]

    def __str__(self):
        return f"{self.user} on {self.project} ({self.role})"


class ContactSide(models.TextChoices):
    EXECUTIONER = "executioner", "Executioner team"
    CLIENT = "client", "Client"
    ORGANIZER = "organizer", "Organizer"
    VENDOR = "vendor", "Vendor"


class ProjectContact(BaseModel):
    """People shown on the project's contact card (tap to call / WhatsApp)."""

    project = models.ForeignKey(Project, on_delete=models.CASCADE, related_name="contacts")
    person = models.ForeignKey("directory.Person", on_delete=models.CASCADE, related_name="project_contacts")
    side = models.CharField(max_length=20, choices=ContactSide.choices)
    role_label = models.CharField(max_length=100, blank=True, help_text="e.g. Brand manager, Site supervisor")
    is_primary = models.BooleanField(default=False)
    visible_to_client = models.BooleanField(default=True)
    sort_order = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["side", "sort_order", "person__full_name"]
        constraints = [models.UniqueConstraint(fields=["project", "person", "side"], name="uniq_project_contact")]

    def __str__(self):
        return f"{self.person} ({self.side}) on {self.project}"
