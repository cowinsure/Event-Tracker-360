from django.conf import settings
from django.db import models

from core.models import BaseModel


class OrganizationKind(models.TextChoices):
    CLIENT = "client", "Client"
    ORGANIZER = "organizer", "Event organizer"
    VENDOR = "vendor", "Vendor"
    CONTRACTOR = "contractor", "Labour contractor"
    OTHER = "other", "Other"


class Organization(BaseModel):
    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="organizations")
    name = models.CharField(max_length=200)
    kind = models.CharField(max_length=20, choices=OrganizationKind.choices, default=OrganizationKind.CLIENT)
    phone = models.CharField(max_length=30, blank=True)
    email = models.EmailField(blank=True)
    address = models.TextField(blank=True)
    website = models.URLField(blank=True)
    logo = models.ImageField(upload_to="organizations/logos/", blank=True)
    notes = models.TextField(blank=True)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["name"]
        indexes = [models.Index(fields=["tenant", "name"])]

    def __str__(self):
        return self.name


class Person(BaseModel):
    """Central directory of everyone the company deals with: contacts, staff, labour.

    A Person is not a login. Link `user` when the person also uses the app.
    Anywhere the app needs a person (contacts, teams, later manpower) it picks
    from this table; a quick add needs only a name.
    """

    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="people")
    full_name = models.CharField(max_length=150)
    phone = models.CharField(max_length=30, blank=True)
    whatsapp = models.CharField(max_length=30, blank=True, help_text="Leave blank if same as phone")
    email = models.EmailField(blank=True)
    photo = models.ImageField(upload_to="people/", blank=True)
    designation = models.CharField(max_length=100, blank=True)
    skill_type = models.CharField(max_length=100, blank=True, help_text="e.g. Carpenter, Painter, Electrician")
    tools = models.TextField(blank=True, help_text="Tools or instruments the person brings")
    notes = models.TextField(blank=True)
    organization = models.ForeignKey(
        Organization, null=True, blank=True, on_delete=models.SET_NULL, related_name="people"
    )
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="person_records"
    )
    is_active = models.BooleanField(default=True)
    disabled_reason = models.TextField(blank=True)

    class Meta:
        ordering = ["full_name"]
        indexes = [models.Index(fields=["tenant", "full_name"]), models.Index(fields=["tenant", "phone"])]

    def __str__(self):
        return self.full_name

    @property
    def whatsapp_number(self) -> str:
        return self.whatsapp or self.phone


class Team(BaseModel):
    tenant = models.ForeignKey("accounts.Tenant", on_delete=models.CASCADE, related_name="teams")
    name = models.CharField(max_length=150)
    description = models.TextField(blank=True)
    lead = models.ForeignKey(Person, null=True, blank=True, on_delete=models.SET_NULL, related_name="led_teams")
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["name"]

    def __str__(self):
        return self.name


class TeamMember(BaseModel):
    team = models.ForeignKey(Team, on_delete=models.CASCADE, related_name="members")
    person = models.ForeignKey(Person, on_delete=models.CASCADE, related_name="team_memberships")
    role_label = models.CharField(max_length=100, blank=True)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["person__full_name"]
        constraints = [models.UniqueConstraint(fields=["team", "person"], name="uniq_team_person")]

    def __str__(self):
        return f"{self.person} in {self.team}"
