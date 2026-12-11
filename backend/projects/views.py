from datetime import timedelta

from django.conf import settings
from django.db import transaction
from django.db.models import Count, Q
from django.utils import timezone
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response

from accounts.models import TenantMembership
from accounts.serializers import find_or_create_user
from core.choices import INTERNAL_ROLES, MANAGER_ROLES, Visibility
from core.tenancy import get_tenant_membership
from tracking.models import ActivityLog, ApprovalState, Item, ProgressUpdate, UpdatePhoto, Verb, WorkStatus
from tracking.serializers import UpdatePhotoSerializer
from tracking.services import log_activity
from tracking.views import timeline_response

from .access import accessible_projects, is_external, require_project_role
from .models import Project, ProjectContact, ProjectMembership, ProjectRole
from .serializers import (
    ProjectContactSerializer,
    ProjectMemberAddSerializer,
    ProjectMembershipSerializer,
    ProjectSerializer,
)


class ProjectViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin,
                     mixins.UpdateModelMixin, viewsets.GenericViewSet):
    """Projects the user can open, across all tenants. Filters: status, tenant, search."""

    serializer_class = ProjectSerializer
    http_method_names = ["get", "post", "patch", "head", "options"]

    def get_queryset(self):
        qs = accessible_projects(self.request.user).select_related(
            "tenant", "client_organization", "organizer_organization"
        )
        p = self.request.query_params
        if p.get("status"):
            qs = qs.filter(status__in=p["status"].split(","))
        if p.get("tenant"):
            qs = qs.filter(tenant_id=p["tenant"])
        if p.get("search"):
            qs = qs.filter(Q(name__icontains=p["search"]) | Q(code__icontains=p["search"]) |
                           Q(venue_name__icontains=p["search"]))
        return qs

    def get_serializer_context(self):
        ctx = super().get_serializer_context()
        if self.action == "create":
            ctx["tenant"] = get_tenant_membership(self.request).tenant
        return ctx

    @transaction.atomic
    def perform_create(self, serializer):
        """Any active staff member may start a project; non-admins become its team leader."""
        membership = get_tenant_membership(self.request)
        project = serializer.save(tenant=membership.tenant, created_by=self.request.user)
        if not membership.is_admin:
            ProjectMembership.objects.create(
                project=project, user=self.request.user, role=ProjectRole.TEAM_LEADER, added_by=self.request.user
            )
        log_activity(project, Verb.PROJECT_CREATED, f"Project created: {project.name}", actor=self.request.user)

    def perform_update(self, serializer):
        project = serializer.instance
        require_project_role(self.request.user, project, MANAGER_ROLES)
        before = {f: getattr(project, f) for f in serializer.validated_data}
        project = serializer.save()
        changed = sorted(f for f, old in before.items() if getattr(project, f) != old and f != "budget")
        if changed:
            log_activity(project, Verb.PROJECT_UPDATED, f"Project edited: {', '.join(changed)}",
                         actor=self.request.user, data={"fields": changed})

    # ------------------------------------------------------------------ members

    @action(detail=True, methods=["get", "post"])
    def members(self, request, pk=None):
        """GET: everyone on the project (visible to all roles, so the client sees the team).
        POST {phone, full_name, role, password?}: invite by phone."""
        project = self.get_object()
        if request.method == "GET":
            role = require_project_role(request.user, project)
            qs = project.memberships.select_related("user")
            qs = qs.filter(is_active=True) if is_external(role) else qs
            return Response(ProjectMembershipSerializer(qs, many=True).data)

        require_project_role(request.user, project, MANAGER_ROLES)
        data = ProjectMemberAddSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        v = data.validated_data
        with transaction.atomic():
            user, _ = find_or_create_user(phone=v["phone"], full_name=v["full_name"],
                                          email=v.get("email") or None, password=v.get("password"))
            if v["role"] in INTERNAL_ROLES:
                # Staff must belong to the company; add them as a plain member if new.
                TenantMembership.objects.get_or_create(tenant_id=project.tenant_id, user=user)
            membership, created = ProjectMembership.objects.get_or_create(
                project=project, user=user, defaults={"role": v["role"], "added_by": request.user}
            )
            if not created:
                membership.role, membership.is_active, membership.disabled_reason = v["role"], True, ""
                membership.save()
            log_activity(project, Verb.MEMBER_ADDED, f"{user.full_name} added as {membership.get_role_display()}",
                         actor=request.user, visibility=Visibility.INTERNAL)
        return Response(ProjectMembershipSerializer(membership).data,
                        status=status.HTTP_201_CREATED if created else status.HTTP_200_OK)

    @action(detail=True, methods=["post"], url_path=r"members/(?P<membership_id>[^/.]+)/(?P<op>disable|enable)")
    def toggle_member(self, request, pk=None, membership_id=None, op=None):
        project = self.get_object()
        require_project_role(request.user, project, MANAGER_ROLES)
        membership = project.memberships.filter(pk=membership_id).select_related("user").first()
        if membership is None:
            raise ValidationError({"membership": "Not found on this project."})
        if membership.user_id == request.user.id:
            raise ValidationError("You cannot disable yourself.")
        membership.is_active = op == "enable"
        membership.disabled_reason = "" if membership.is_active else (request.data.get("reason") or "").strip()
        membership.save()
        if not membership.is_active:
            log_activity(project, Verb.MEMBER_DISABLED, f"{membership.user.full_name}'s access removed",
                         actor=request.user, visibility=Visibility.INTERNAL)
        return Response(ProjectMembershipSerializer(membership).data)

    # ------------------------------------------------------------------ contacts

    @action(detail=True, methods=["get", "post"])
    def contacts(self, request, pk=None):
        """Contact card (tap to call / WhatsApp). POST {person, side, role_label, ...} to add."""
        project = self.get_object()
        if request.method == "GET":
            role = require_project_role(request.user, project)
            qs = project.contacts.select_related("person")
            if is_external(role):
                qs = qs.filter(visible_to_client=True)
            return Response(ProjectContactSerializer(qs, many=True).data)
        require_project_role(request.user, project, MANAGER_ROLES)
        serializer = ProjectContactSerializer(data=request.data, context={"project": project})
        serializer.is_valid(raise_exception=True)
        contact, created = ProjectContact.objects.update_or_create(
            project=project, person=serializer.validated_data["person"], side=serializer.validated_data["side"],
            defaults={k: v for k, v in serializer.validated_data.items() if k not in ("person", "side")},
        )
        return Response(ProjectContactSerializer(contact).data,
                        status=status.HTTP_201_CREATED if created else status.HTTP_200_OK)

    @action(detail=True, methods=["post"], url_path=r"contacts/(?P<contact_id>[^/.]+)/remove")
    def remove_contact(self, request, pk=None, contact_id=None):
        project = self.get_object()
        require_project_role(request.user, project, MANAGER_ROLES)
        project.contacts.filter(pk=contact_id).delete()  # a card entry, not a record: safe to remove
        return Response(status=status.HTTP_204_NO_CONTENT)

    # ------------------------------------------------------------------ dashboard & timeline

    @action(detail=True, methods=["get"])
    def dashboard(self, request, pk=None):
        project = self.get_object()
        role = require_project_role(request.user, project)
        internal = not is_external(role)
        items = Item.objects.filter(project=project, is_active=True)
        masters = items.filter(parent__isnull=True)
        by_status = {s: 0 for s in WorkStatus.values}
        for row in masters.values("work_status").annotate(n=Count("id")):
            by_status[row["work_status"]] = row["n"]
        stale_before = timezone.now() - timedelta(minutes=settings.TRACKER["STALE_ITEM_MINUTES"])
        stale = masters.exclude(work_status=WorkStatus.COMPLETED).filter(
            Q(last_update_at__isnull=True) | Q(last_update_at__lt=stale_before)
        ).filter(Q(children__isnull=True) | Q(children__is_active=False)).distinct().count() if internal else None

        photos = UpdatePhoto.objects.filter(update__project=project).select_related("update")
        if not internal:
            photos = photos.filter(update__visibility=Visibility.SHARED)
        return Response({
            "project": ProjectSerializer(project, context=self.get_serializer_context()).data,
            "progress": {"reported": project.reported_progress, "approved": project.approved_progress},
            "master_items": {"total": masters.count(), "by_status": by_status},
            "sub_items": {
                "total": items.filter(parent__isnull=False).count(),
                "completed": items.filter(parent__isnull=False, work_status=WorkStatus.COMPLETED).count(),
            },
            "flagged": {
                flag: items.filter(flag=flag).count() for flag in ("warning", "danger", "high_priority")
            },
            "pending_approvals": ProgressUpdate.objects.filter(
                project=project, approval_state=ApprovalState.PENDING
            ).count(),
            "inactive_items": Item.objects.filter(project=project, is_active=False).count(),
            "stale_master_items": stale,
            "latest_photos": UpdatePhotoSerializer(
                photos.order_by("-created_at")[:12], many=True, context=self.get_serializer_context()
            ).data,
        })

    @action(detail=True, methods=["get"])
    def timeline(self, request, pk=None):
        """Whole-project activity, newest first. Filters: verb=a,b  before=<ISO datetime>."""
        project = self.get_object()
        require_project_role(request.user, project)
        return timeline_response(self, ActivityLog.objects.filter(project=project))
