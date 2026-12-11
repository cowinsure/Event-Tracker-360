"""Create demo data for local development: one company, four users, one project.

    python manage.py seed_demo

Safe to run again: existing demo records are reused. The demo logins (phone +
password) are printed at the end. They are for local testing only.
"""

from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone

from accounts.models import Tenant, TenantMembership, TenantRole, User
from directory.models import Organization, OrganizationKind, Person
from projects.models import ContactSide, Project, ProjectContact, ProjectMembership, ProjectRole
from tracking.models import Item
from tracking.services import log_activity, on_item_created, recalculate_progress
from tracking.models import Verb

DEMO_PASSWORD = "demo-pass-123"
USERS = [
    ("+15550000001", "Olivia Owner", TenantRole.OWNER, None),
    ("+15550000002", "Tariq Leader", TenantRole.MEMBER, ProjectRole.TEAM_LEADER),
    ("+15550000003", "Farah Field", TenantRole.MEMBER, ProjectRole.FIELD_AGENT),
    ("+15550000004", "Chris Client", None, ProjectRole.CLIENT),
]
ITEMS = [
    ("Photo booth", "Hall B, stall 12", 1, "set", [
        ("Board wall 10x10 ft", 3), ("PVC print", 2), ("Carpet 10x10 ft", 1), ("Lights", 1), ("Paint area", 1),
    ]),
    ("Main stage 40x20 ft", "Hall A", 1, "set", [("Truss frame", 3), ("Stage deck", 2), ("Backdrop print", 2)]),
    ("Entrance arch", "Gate 1", 1, "pcs", []),
    ("Street branding banners", "Approach road", 20, "pcs", []),
    ("Brand cutouts", "Foyer", 6, "pcs", []),
]


class Command(BaseCommand):
    help = "Create demo company, users, project and items for local testing."

    @transaction.atomic
    def handle(self, *args, **options):
        users = {}
        for phone, name, _, _ in USERS:
            user = User.objects.filter(phone=phone).first()
            if user is None:
                user = User.objects.create_user(phone=phone, password=DEMO_PASSWORD, full_name=name)
            users[phone] = user

        tenant, _ = Tenant.objects.get_or_create(name="Demo Event Works")
        for phone, _, tenant_role, _ in USERS:
            if tenant_role:
                TenantMembership.objects.get_or_create(tenant=tenant, user=users[phone], defaults={"role": tenant_role})

        client_org, _ = Organization.objects.get_or_create(
            tenant=tenant, name="Acme Beverages", defaults={"kind": OrganizationKind.CLIENT}
        )
        organizer, _ = Organization.objects.get_or_create(
            tenant=tenant, name="City Trade Fair", defaults={"kind": OrganizationKind.ORGANIZER}
        )
        project, created = Project.objects.get_or_create(
            tenant=tenant, name="Acme Pavilion – City Trade Fair",
            defaults={
                "status": "active", "client_organization": client_org, "organizer_organization": organizer,
                "venue_name": "City Expo Centre", "venue_access_notes": "Gate 3 open 24h during build",
                "start_at": timezone.now(), "end_at": timezone.now() + timezone.timedelta(days=3),
                "created_by": users["+15550000001"],
            },
        )
        for phone, _, _, project_role in USERS:
            if project_role:
                ProjectMembership.objects.get_or_create(project=project, user=users[phone],
                                                        defaults={"role": project_role})
        for phone, label, side in [("+15550000002", "Site lead", ContactSide.EXECUTIONER),
                                   ("+15550000004", "Brand manager", ContactSide.CLIENT)]:
            person, _ = Person.objects.get_or_create(
                tenant=tenant, user=users[phone],
                defaults={"full_name": users[phone].full_name, "phone": phone},
            )
            ProjectContact.objects.get_or_create(project=project, person=person, side=side,
                                                 defaults={"role_label": label})

        if created:
            owner = users["+15550000001"]
            log_activity(project, Verb.PROJECT_CREATED, f"Project created: {project.name}", actor=owner)
            for order, (name, placement, qty, unit, subs) in enumerate(ITEMS):
                master = Item.objects.create(
                    tenant=tenant, project=project, name=name, placement=placement, quantity=qty, unit=unit,
                    sort_order=order, created_by=owner,
                )
                on_item_created(master, owner)
                for sub_order, (sub_name, weight) in enumerate(subs):
                    sub = Item.objects.create(
                        tenant=tenant, project=project, parent=master, name=sub_name, weight=weight,
                        sort_order=sub_order, created_by=owner,
                    )
                    on_item_created(sub, owner)
            recalculate_progress(project)

        self.stdout.write(self.style.SUCCESS(f"Demo project: {project.name} ({project.id})"))
        self.stdout.write(f"All demo users have the password: {DEMO_PASSWORD}")
        for phone, name, _, role in USERS:
            self.stdout.write(f"  {phone}  {name:<14} {role or 'owner (admin)'}")
