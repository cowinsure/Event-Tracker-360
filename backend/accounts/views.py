from django.db import transaction
from django.utils import timezone
from rest_framework import generics, mixins, permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import PermissionDenied, ValidationError
from rest_framework.response import Response
from rest_framework_simplejwt.tokens import RefreshToken

from core.tenancy import get_tenant_membership

from .models import Tenant, TenantMembership, TenantRole
from .serializers import (
    MembershipCreateSerializer,
    MembershipSerializer,
    MeSerializer,
    RegisterSerializer,
    TenantSerializer,
    find_or_create_user,
)


def tokens_for(user):
    refresh = RefreshToken.for_user(user)
    return {"refresh": str(refresh), "access": str(refresh.access_token)}


class RegisterView(generics.GenericAPIView):
    permission_classes = [permissions.AllowAny]
    serializer_class = RegisterSerializer

    def post(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        return Response(
            {"user": MeSerializer(user, context={"request": request}).data, **tokens_for(user)},
            status=status.HTTP_201_CREATED,
        )


class MeView(generics.RetrieveUpdateAPIView):
    serializer_class = MeSerializer
    http_method_names = ["get", "patch", "head", "options"]

    def get_object(self):
        return self.request.user


class TenantViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin,
                    mixins.UpdateModelMixin, viewsets.GenericViewSet):
    """Tenants (executioner companies) the user works for. Creating one makes you its owner."""

    serializer_class = TenantSerializer
    http_method_names = ["get", "post", "patch", "head", "options"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return Tenant.objects.none()
        return Tenant.objects.filter(
            memberships__user=self.request.user, memberships__is_active=True, is_active=True
        ).distinct()

    def perform_update(self, serializer):
        membership = serializer.instance.memberships.filter(user=self.request.user, is_active=True).first()
        if not membership or not membership.is_admin:
            raise PermissionDenied("Only tenant owners and admins can edit the company.")
        serializer.save()


class MembershipViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.UpdateModelMixin,
                        viewsets.GenericViewSet):
    """Staff of the current tenant (X-Tenant-ID). Owners/admins manage them."""

    serializer_class = MembershipSerializer
    http_method_names = ["get", "post", "patch", "head", "options"]
    filterset_fields = ["role", "is_active"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return TenantMembership.objects.none()
        me = get_tenant_membership(self.request)
        return TenantMembership.objects.filter(tenant=me.tenant).select_related("user").order_by("user__full_name")

    def create(self, request):
        me = get_tenant_membership(request, admin=True)
        data = MembershipCreateSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        v = data.validated_data
        if v["role"] == TenantRole.OWNER and me.role != TenantRole.OWNER:
            raise PermissionDenied("Only an owner can add another owner.")
        with transaction.atomic():
            user, _ = find_or_create_user(
                phone=v["phone"], full_name=v["full_name"], email=v.get("email") or None, password=v.get("password")
            )
            membership, created = TenantMembership.objects.get_or_create(
                tenant=me.tenant, user=user, defaults={"role": v["role"], "title": v.get("title", "")}
            )
            if not created:
                raise ValidationError({"phone": "This person is already a member of the company."})
        return Response(MembershipSerializer(membership).data, status=status.HTTP_201_CREATED)

    def perform_update(self, serializer):
        me = get_tenant_membership(self.request, admin=True)
        target = serializer.instance
        new_role = serializer.validated_data.get("role", target.role)
        if TenantRole.OWNER in (new_role, target.role) and new_role != target.role and me.role != TenantRole.OWNER:
            raise PermissionDenied("Only an owner can grant or remove the owner role.")
        if target.role == TenantRole.OWNER and new_role != TenantRole.OWNER:
            self._ensure_another_owner(target)
        serializer.save()

    @action(detail=True, methods=["post"])
    def disable(self, request, pk=None):
        """One tap: cut this person's access to every project of the company."""
        me = get_tenant_membership(request, admin=True)
        target = self.get_object()
        if target.user_id == request.user.id:
            raise ValidationError("You cannot disable yourself.")
        if target.role == TenantRole.OWNER:
            if me.role != TenantRole.OWNER:
                raise PermissionDenied("Only an owner can disable an owner.")
            self._ensure_another_owner(target)
        target.is_active = False
        target.disabled_reason = (request.data.get("reason") or "").strip()
        target.disabled_at = timezone.now()
        target.disabled_by = request.user
        target.save()
        return Response(MembershipSerializer(target).data)

    @action(detail=True, methods=["post"])
    def enable(self, request, pk=None):
        get_tenant_membership(request, admin=True)
        target = self.get_object()
        target.is_active = True
        target.disabled_reason = ""
        target.disabled_at = None
        target.disabled_by = None
        target.save()
        return Response(MembershipSerializer(target).data)

    @staticmethod
    def _ensure_another_owner(target):
        others = TenantMembership.objects.filter(
            tenant=target.tenant, role=TenantRole.OWNER, is_active=True
        ).exclude(pk=target.pk)
        if not others.exists():
            raise ValidationError("A company must keep at least one active owner.")
