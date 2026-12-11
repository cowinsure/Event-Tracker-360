from rest_framework import serializers

from .models import Organization, Person, Team, TeamMember


class TenantOwnedSerializer(serializers.ModelSerializer):
    """Checks that related records point inside the request's tenant."""

    tenant_fk_fields: tuple[str, ...] = ()

    def validate(self, attrs):
        tenant = self.context["tenant"]
        for name in self.tenant_fk_fields:
            obj = attrs.get(name)
            if obj is not None and obj.tenant_id != tenant.id:
                raise serializers.ValidationError({name: "Not found in this company."})
        return attrs


class OrganizationMiniSerializer(serializers.ModelSerializer):
    class Meta:
        model = Organization
        fields = ["id", "name", "kind", "phone", "logo"]


class OrganizationSerializer(TenantOwnedSerializer):
    class Meta:
        model = Organization
        fields = ["id", "name", "kind", "phone", "email", "address", "website", "logo", "notes",
                  "is_active", "created_at", "updated_at"]
        read_only_fields = ["id", "is_active", "created_at", "updated_at"]


class PersonMiniSerializer(serializers.ModelSerializer):
    whatsapp_number = serializers.CharField(read_only=True)

    class Meta:
        model = Person
        fields = ["id", "full_name", "phone", "whatsapp_number", "designation", "photo"]


class PersonSerializer(TenantOwnedSerializer):
    tenant_fk_fields = ("organization",)
    whatsapp_number = serializers.CharField(read_only=True)
    organization_detail = OrganizationMiniSerializer(source="organization", read_only=True)

    class Meta:
        model = Person
        fields = ["id", "full_name", "phone", "whatsapp", "whatsapp_number", "email", "photo", "designation",
                  "skill_type", "tools", "notes", "organization", "organization_detail", "user",
                  "is_active", "disabled_reason", "created_at", "updated_at"]
        read_only_fields = ["id", "user", "is_active", "disabled_reason", "created_at", "updated_at"]


class TeamMemberSerializer(serializers.ModelSerializer):
    person_detail = PersonMiniSerializer(source="person", read_only=True)

    class Meta:
        model = TeamMember
        fields = ["id", "person", "person_detail", "role_label", "is_active", "created_at"]
        read_only_fields = ["id", "is_active", "created_at"]


class TeamSerializer(TenantOwnedSerializer):
    tenant_fk_fields = ("lead",)
    lead_detail = PersonMiniSerializer(source="lead", read_only=True)
    members = TeamMemberSerializer(many=True, read_only=True)

    class Meta:
        model = Team
        fields = ["id", "name", "description", "lead", "lead_detail", "is_active", "members", "created_at"]
        read_only_fields = ["id", "is_active", "created_at"]
