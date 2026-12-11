from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction
from rest_framework import serializers

from core.utils import normalize_phone

from .models import Tenant, TenantMembership, TenantRole

User = get_user_model()


class UserMiniSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        fields = ["id", "full_name", "avatar"]


class UserContactSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        fields = ["id", "full_name", "phone", "email", "avatar"]


class TenantMiniSerializer(serializers.ModelSerializer):
    class Meta:
        model = Tenant
        fields = ["id", "name", "logo", "currency"]


class MyMembershipSerializer(serializers.ModelSerializer):
    tenant = TenantMiniSerializer(read_only=True)

    class Meta:
        model = TenantMembership
        fields = ["id", "tenant", "role", "title"]


class MeSerializer(serializers.ModelSerializer):
    memberships = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = ["id", "phone", "email", "full_name", "avatar", "date_joined", "memberships"]
        read_only_fields = ["id", "phone", "date_joined"]

    def get_memberships(self, user):
        qs = user.tenant_memberships.filter(is_active=True, tenant__is_active=True).select_related("tenant")
        return MyMembershipSerializer(qs, many=True, context=self.context).data


def find_or_create_user(*, phone, full_name, email=None, password=None):
    """Find a user by phone, or create one. Never changes an existing user's password."""
    phone = normalize_phone(phone)
    user = User.objects.filter(phone=phone).first()
    if user:
        return user, False
    if not password:
        raise serializers.ValidationError({"password": "Set a temporary password for a new user."})
    if email and User.objects.filter(email__iexact=email).exists():
        raise serializers.ValidationError({"email": "Another user already has this email."})
    try:
        validate_password(password, User(phone=phone, full_name=full_name))
    except DjangoValidationError as e:
        raise serializers.ValidationError({"password": list(e.messages)}) from e
    return User.objects.create_user(phone=phone, password=password, full_name=full_name, email=email), True


class RegisterSerializer(serializers.Serializer):
    phone = serializers.CharField(max_length=20)
    full_name = serializers.CharField(max_length=150)
    email = serializers.EmailField(required=False, allow_blank=True)
    password = serializers.CharField(write_only=True)

    def validate_phone(self, value):
        value = normalize_phone(value)
        if User.objects.filter(phone=value).exists():
            raise serializers.ValidationError("This phone number is already registered.")
        return value

    def validate_email(self, value):
        if value and User.objects.filter(email__iexact=value).exists():
            raise serializers.ValidationError("This email is already registered.")
        return value or None

    def validate(self, attrs):
        validate_password(attrs["password"], User(phone=attrs["phone"], full_name=attrs["full_name"]))
        return attrs

    def create(self, validated_data):
        return User.objects.create_user(**validated_data)


class TenantSerializer(serializers.ModelSerializer):
    my_role = serializers.SerializerMethodField()

    class Meta:
        model = Tenant
        fields = ["id", "name", "phone", "email", "address", "logo", "currency", "is_active", "my_role", "created_at"]
        read_only_fields = ["id", "is_active", "created_at"]

    def get_my_role(self, tenant):
        request = self.context.get("request")
        m = tenant.memberships.filter(user=request.user, is_active=True).first() if request else None
        return m.role if m else None

    @transaction.atomic
    def create(self, validated_data):
        tenant = super().create(validated_data)
        TenantMembership.objects.create(tenant=tenant, user=self.context["request"].user, role=TenantRole.OWNER)
        return tenant


class MembershipSerializer(serializers.ModelSerializer):
    user = UserContactSerializer(read_only=True)

    class Meta:
        model = TenantMembership
        fields = ["id", "user", "role", "title", "is_active", "disabled_reason", "disabled_at", "created_at"]
        read_only_fields = ["id", "user", "is_active", "disabled_reason", "disabled_at", "created_at"]


class MembershipCreateSerializer(serializers.Serializer):
    """Add staff by phone. Creates the login if the phone is new."""

    phone = serializers.CharField(max_length=20)
    full_name = serializers.CharField(max_length=150)
    email = serializers.EmailField(required=False, allow_blank=True)
    password = serializers.CharField(write_only=True, required=False, allow_blank=True)
    role = serializers.ChoiceField(choices=TenantRole.choices, default=TenantRole.MEMBER)
    title = serializers.CharField(max_length=100, required=False, allow_blank=True)
