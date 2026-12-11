from rest_framework import serializers

from accounts.serializers import UserContactSerializer
from directory.serializers import OrganizationMiniSerializer, PersonMiniSerializer

from .access import get_project_role, is_external
from .models import Project, ProjectContact, ProjectMembership, ProjectRole

INTERNAL_ONLY_PROJECT_FIELDS = ("budget",)


class ProjectSerializer(serializers.ModelSerializer):
    client_organization_detail = OrganizationMiniSerializer(source="client_organization", read_only=True)
    organizer_organization_detail = OrganizationMiniSerializer(source="organizer_organization", read_only=True)
    tenant_name = serializers.CharField(source="tenant.name", read_only=True)
    my_role = serializers.SerializerMethodField()

    class Meta:
        model = Project
        fields = [
            "id", "tenant", "tenant_name", "name", "code", "description", "status",
            "client_organization", "client_organization_detail",
            "organizer_organization", "organizer_organization_detail",
            "venue_name", "venue_address", "venue_latitude", "venue_longitude", "venue_access_notes",
            "timezone", "start_at", "end_at", "budget", "cover_image",
            "reported_progress", "approved_progress", "my_role", "created_at", "updated_at",
        ]
        read_only_fields = ["id", "tenant", "reported_progress", "approved_progress", "created_at", "updated_at"]

    def get_my_role(self, project):
        request = self.context.get("request")
        return get_project_role(request.user, project) if request else None

    def validate(self, attrs):
        tenant = self.context.get("tenant") or (self.instance.tenant if self.instance else None)
        for name in ("client_organization", "organizer_organization"):
            org = attrs.get(name)
            if org is not None and tenant is not None and org.tenant_id != tenant.id:
                raise serializers.ValidationError({name: "Not found in this company."})
        start, end = attrs.get("start_at"), attrs.get("end_at")
        if self.instance:
            start = start or self.instance.start_at
            end = end or self.instance.end_at
        if start and end and end < start:
            raise serializers.ValidationError({"end_at": "End must be after start."})
        return attrs

    def to_representation(self, instance):
        data = super().to_representation(instance)
        if is_external(self.get_my_role(instance)):
            for f in INTERNAL_ONLY_PROJECT_FIELDS:
                data.pop(f, None)
        return data


class ProjectMembershipSerializer(serializers.ModelSerializer):
    user = UserContactSerializer(read_only=True)

    class Meta:
        model = ProjectMembership
        fields = ["id", "user", "role", "is_active", "disabled_reason", "created_at"]
        read_only_fields = fields


class ProjectMemberAddSerializer(serializers.Serializer):
    """Invite someone to a project by phone. New phones get a login with a temporary password."""

    phone = serializers.CharField(max_length=20)
    full_name = serializers.CharField(max_length=150)
    email = serializers.EmailField(required=False, allow_blank=True)
    password = serializers.CharField(write_only=True, required=False, allow_blank=True)
    role = serializers.ChoiceField(choices=ProjectRole.choices)


class ProjectContactSerializer(serializers.ModelSerializer):
    person_detail = PersonMiniSerializer(source="person", read_only=True)

    class Meta:
        model = ProjectContact
        fields = ["id", "person", "person_detail", "side", "role_label", "is_primary",
                  "visible_to_client", "sort_order"]
        read_only_fields = ["id"]

    def validate_person(self, person):
        project = self.context["project"]
        if person.tenant_id != project.tenant_id:
            raise serializers.ValidationError("Not found in this company.")
        return person
