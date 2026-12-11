"""Who may see and do what inside a project.

Rules
- Tenant owner/admin  -> ADMIN on every project of the tenant.
- Project membership  -> its role (team_leader, field_agent, client, organizer).
- Internal roles (team_leader, field_agent) also need an *active* tenant
  membership, so disabling a staff member in the company cuts all access.
- Anyone else gets 404, so project ids don't leak.
"""

from django.db.models import Q
from rest_framework.exceptions import NotFound, PermissionDenied

from accounts.models import TenantMembership, TenantRole
from core.choices import EXTERNAL_ROLES, INTERNAL_ROLES, Role

from .models import Project, ProjectMembership


def _admin_tenant_ids(user):
    return TenantMembership.objects.filter(
        user=user, is_active=True, role__in=[TenantRole.OWNER, TenantRole.ADMIN]
    ).values("tenant_id")


def internal_projects(user):
    """Projects where the user is internal staff (may see internal content)."""
    if not user.is_authenticated:
        return Project.objects.none()
    staff_tenants = TenantMembership.objects.filter(user=user, is_active=True).values("tenant_id")
    internal_member = ProjectMembership.objects.filter(
        user=user, is_active=True, role__in=list(INTERNAL_ROLES), project__tenant__in=staff_tenants
    ).values("project_id")
    return Project.objects.filter(
        Q(tenant__in=_admin_tenant_ids(user)) | Q(id__in=internal_member), tenant__is_active=True
    )


def accessible_projects(user):
    if not user.is_authenticated:
        return Project.objects.none()
    external_member = ProjectMembership.objects.filter(
        user=user, is_active=True, role__in=list(EXTERNAL_ROLES)
    ).values("project_id")
    internal_ids = internal_projects(user).values("id")
    return Project.objects.filter(Q(id__in=internal_ids) | Q(id__in=external_member), tenant__is_active=True)


def get_project_role(user, project) -> str | None:
    if not user or not user.is_authenticated:
        return None
    cache = user.__dict__.setdefault("_project_role_cache", {})
    if project.pk in cache:
        return cache[project.pk]
    role = _compute_role(user, project)
    cache[project.pk] = role
    return role


def _compute_role(user, project):
    tm = TenantMembership.objects.filter(
        tenant_id=project.tenant_id, user=user, is_active=True, tenant__is_active=True
    ).first()
    if tm and tm.is_admin:
        return Role.ADMIN
    pm = ProjectMembership.objects.filter(project_id=project.pk, user=user, is_active=True).first()
    if pm is None:
        return None
    if pm.role in INTERNAL_ROLES and tm is None:
        return None
    return pm.role


def require_project_role(user, project, allowed=None) -> str:
    role = get_project_role(user, project)
    if role is None:
        raise NotFound("Project not found.")
    if allowed is not None and role not in allowed:
        raise PermissionDenied("Your role on this project does not allow this.")
    return role


def is_external(role) -> bool:
    return role in EXTERNAL_ROLES


def project_leaders(project):
    """Users who approve work on a project: its team leaders, else tenant admins."""
    from django.contrib.auth import get_user_model

    User = get_user_model()
    staff_tenants = TenantMembership.objects.filter(tenant_id=project.tenant_id, is_active=True)
    leaders = User.objects.filter(
        project_memberships__project=project,
        project_memberships__is_active=True,
        project_memberships__role=Role.TEAM_LEADER,
        tenant_memberships__in=staff_tenants,
        is_active=True,
    ).distinct()
    if leaders.exists():
        return list(leaders)
    return list(
        User.objects.filter(
            tenant_memberships__in=staff_tenants.filter(role__in=[TenantRole.OWNER, TenantRole.ADMIN]),
            is_active=True,
        ).distinct()
    )
