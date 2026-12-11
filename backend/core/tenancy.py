"""Resolve which tenant (event executioner company) a request acts for.

Tenant-wide resources (people, organizations, teams, members, new projects)
need a tenant. The app sends it in the X-Tenant-ID header; a user who belongs
to exactly one tenant may omit it.
"""

import uuid

from rest_framework.exceptions import PermissionDenied, ValidationError

from accounts.models import TenantMembership

TENANT_HEADER = "X-Tenant-ID"


def get_tenant_membership(request, *, admin: bool = False) -> TenantMembership:
    cached = getattr(request, "_tenant_membership", None)
    if cached is None:
        cached = _resolve(request)
        request._tenant_membership = cached
    if admin and not cached.is_admin:
        raise PermissionDenied("Only tenant owners and admins can do this.")
    return cached


def _resolve(request) -> TenantMembership:
    memberships = TenantMembership.objects.filter(
        user=request.user, is_active=True, tenant__is_active=True
    ).select_related("tenant")
    raw = request.headers.get(TENANT_HEADER)
    if raw:
        try:
            tenant_id = uuid.UUID(raw)
        except ValueError:
            raise ValidationError({TENANT_HEADER: "Not a valid tenant id."})
        membership = memberships.filter(tenant_id=tenant_id).first()
        if membership is None:
            raise PermissionDenied("You are not an active member of this tenant.")
        return membership
    found = list(memberships[:2])
    if len(found) == 1:
        return found[0]
    if not found:
        raise PermissionDenied("You are not an active member of any tenant.")
    raise ValidationError({TENANT_HEADER: "You belong to several tenants; send this header."})
