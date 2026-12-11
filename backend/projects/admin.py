from django.contrib import admin, messages

from accounts.models import TenantMembership
from core.admin import NoDeleteInline, NoDeleteMixin
from core.choices import INTERNAL_ROLES, Visibility
from tracking.models import Verb
from tracking.services import log_activity

from .models import Project, ProjectContact, ProjectMembership


class MembershipInline(NoDeleteInline):
    model = ProjectMembership
    fk_name = "project"
    raw_id_fields = ["user"]
    readonly_fields = ["added_by"]


class ContactInline(admin.TabularInline):
    """A contact card entry, not a record: removing a row is allowed, as in the app."""

    model = ProjectContact
    extra = 0
    raw_id_fields = ["person"]


@admin.register(Project)
class ProjectAdmin(NoDeleteMixin, admin.ModelAdmin):
    list_display = ["name", "tenant", "status", "venue_name", "start_at", "approved_progress"]
    list_filter = ["status"]
    search_fields = ["name", "code", "venue_name"]
    raw_id_fields = ["client_organization", "organizer_organization"]
    readonly_fields = ["created_by", "reported_progress", "approved_progress"]
    inlines = [MembershipInline, ContactInline]

    def save_model(self, request, obj, form, change):
        if not change:
            obj.created_by = request.user
        super().save_model(request, obj, form, change)
        if not change:
            log_activity(obj, Verb.PROJECT_CREATED, f"Project created: {obj.name}", actor=request.user)
            return
        changed = sorted(f for f in form.changed_data if f != "budget")
        if changed:
            log_activity(obj, Verb.PROJECT_UPDATED, f"Project edited: {', '.join(changed)}",
                         actor=request.user, data={"fields": changed})

    def save_formset(self, request, form, formset, change):
        if formset.model is not ProjectMembership:
            return super().save_formset(request, form, formset, change)
        project = form.instance
        memberships = formset.save(commit=False)
        changed = dict(formset.changed_objects)
        for m in memberships:
            is_new = m.pk is None or m in formset.new_objects
            if is_new:
                m.added_by = request.user
            if not m.is_active and "is_active" in changed.get(m, []) and not m.disabled_reason:
                m.disabled_reason = "Removed in the admin panel"
            m.save()
            if is_new and m.role in INTERNAL_ROLES:
                # Same as the app: project staff must belong to the company.
                tm, _ = TenantMembership.objects.get_or_create(tenant_id=project.tenant_id, user=m.user)
                if not tm.is_active:
                    self.message_user(request, f"{m.user.full_name} is disabled in {project.tenant.name}, so this "
                                               "role has no effect until they are re-enabled there.",
                                      messages.WARNING)
            if is_new:
                log_activity(project, Verb.MEMBER_ADDED, f"{m.user.full_name} added as {m.get_role_display()}",
                             actor=request.user, visibility=Visibility.INTERNAL)
            elif "is_active" in changed.get(m, []) and not m.is_active:
                log_activity(project, Verb.MEMBER_DISABLED, f"{m.user.full_name}'s access removed",
                             actor=request.user, visibility=Visibility.INTERNAL)
        formset.save_m2m()
