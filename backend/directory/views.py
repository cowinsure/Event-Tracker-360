from django.db.models import Q
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response

from core.tenancy import get_tenant_membership

from .models import Organization, Person, Team, TeamMember
from .serializers import OrganizationSerializer, PersonSerializer, TeamMemberSerializer, TeamSerializer


class TenantScopedViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin,
                          mixins.UpdateModelMixin, viewsets.GenericViewSet):
    """Records owned by the current tenant. Nothing is hard-deleted: use deactivate."""

    model = None
    admin_only_writes = False
    search_fields_q: tuple[str, ...] = ()
    http_method_names = ["get", "post", "patch", "head", "options"]

    def membership(self, admin=False):
        return get_tenant_membership(self.request, admin=admin)

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return self.model.objects.none()
        qs = self.model.objects.filter(tenant=self.membership().tenant)
        params = self.request.query_params
        if "is_active" in params:
            qs = qs.filter(is_active=params["is_active"].lower() in ("1", "true"))
        term = params.get("search", "").strip()
        if term and self.search_fields_q:
            q = Q()
            for field in self.search_fields_q:
                q |= Q(**{f"{field}__icontains": term})
            qs = qs.filter(q)
        return qs

    def get_serializer_context(self):
        ctx = super().get_serializer_context()
        if self.request and self.request.user.is_authenticated and not getattr(self, "swagger_fake_view", False):
            ctx["tenant"] = self.membership().tenant
        return ctx

    def perform_create(self, serializer):
        m = self.membership(admin=self.admin_only_writes)
        serializer.save(tenant=m.tenant)

    def perform_update(self, serializer):
        self.membership(admin=self.admin_only_writes)
        serializer.save()

    @action(detail=True, methods=["post"])
    def deactivate(self, request, pk=None):
        self.membership(admin=self.admin_only_writes)
        obj = self.get_object()
        obj.is_active = False
        if hasattr(obj, "disabled_reason"):
            obj.disabled_reason = (request.data.get("reason") or "").strip()
        obj.save()
        return Response(self.get_serializer(obj).data)

    @action(detail=True, methods=["post"])
    def activate(self, request, pk=None):
        self.membership(admin=self.admin_only_writes)
        obj = self.get_object()
        obj.is_active = True
        if hasattr(obj, "disabled_reason"):
            obj.disabled_reason = ""
        obj.save()
        return Response(self.get_serializer(obj).data)


class OrganizationViewSet(TenantScopedViewSet):
    model = Organization
    serializer_class = OrganizationSerializer
    search_fields_q = ("name", "phone", "email")

    def get_queryset(self):
        qs = super().get_queryset()
        kind = self.request.query_params.get("kind")
        return qs.filter(kind=kind) if kind else qs


class PersonViewSet(TenantScopedViewSet):
    """Central person directory. Field staff can quick-add people with just a name."""

    model = Person
    serializer_class = PersonSerializer
    search_fields_q = ("full_name", "phone", "designation", "skill_type")

    def get_queryset(self):
        qs = super().get_queryset().select_related("organization")
        org = self.request.query_params.get("organization")
        return qs.filter(organization_id=org) if org else qs


class TeamViewSet(TenantScopedViewSet):
    model = Team
    serializer_class = TeamSerializer
    admin_only_writes = True
    search_fields_q = ("name",)

    def get_queryset(self):
        return super().get_queryset().select_related("lead").prefetch_related("members__person")

    @action(detail=True, methods=["post"], url_path="members")
    def add_member(self, request, pk=None):
        m = self.membership(admin=True)
        team = self.get_object()
        serializer = TeamMemberSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        person = serializer.validated_data["person"]
        if person.tenant_id != m.tenant_id:
            raise ValidationError({"person": "Not found in this company."})
        member, created = TeamMember.objects.get_or_create(
            team=team, person=person, defaults={"role_label": serializer.validated_data.get("role_label", "")}
        )
        if not created:
            member.is_active = True
            member.role_label = serializer.validated_data.get("role_label", member.role_label)
            member.save()
        return Response(TeamMemberSerializer(member).data, status=status.HTTP_201_CREATED)

    @action(detail=True, methods=["post"], url_path=r"members/(?P<member_id>[^/.]+)/(?P<op>disable|enable)")
    def toggle_member(self, request, pk=None, member_id=None, op=None):
        self.membership(admin=True)
        team = self.get_object()
        member = team.members.filter(pk=member_id).first()
        if member is None:
            raise ValidationError({"member": "Not a member of this team."})
        member.is_active = op == "enable"
        member.save()
        return Response(TeamMemberSerializer(member).data)
