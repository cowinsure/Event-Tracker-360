from django.contrib import admin

from core.admin import NoDeleteInline, NoDeleteMixin

from .models import Organization, Person, Team, TeamMember


@admin.register(Organization)
class OrganizationAdmin(NoDeleteMixin, admin.ModelAdmin):
    list_display = ["name", "kind", "tenant", "phone", "is_active"]
    list_filter = ["kind", "is_active"]
    search_fields = ["name", "phone"]


@admin.register(Person)
class PersonAdmin(NoDeleteMixin, admin.ModelAdmin):
    list_display = ["full_name", "phone", "designation", "skill_type", "tenant", "is_active"]
    list_filter = ["is_active"]
    search_fields = ["full_name", "phone"]
    raw_id_fields = ["organization", "user"]


class TeamMemberInline(NoDeleteInline):
    model = TeamMember
    raw_id_fields = ["person"]


@admin.register(Team)
class TeamAdmin(NoDeleteMixin, admin.ModelAdmin):
    list_display = ["name", "tenant", "lead", "is_active"]
    list_filter = ["is_active"]
    search_fields = ["name"]
    inlines = [TeamMemberInline]
