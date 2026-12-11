from django import forms
from django.contrib import admin, messages
from django.contrib.admin.helpers import ActionForm
from rest_framework.exceptions import ValidationError as ApiValidationError

from core.admin import NoDeleteMixin, ViewOnlyInline, ViewOnlyMixin

from . import services
from .models import ActivityLog, Comment, Item, ProgressUpdate, UpdatePhoto

# Fields that change only through the app's rules (status, flags, disabling,
# progress roll-up), so the timeline, notifications and progress stay correct.
ITEM_RULE_FIELDS = [
    "work_status", "flag", "flag_note", "flagged_at", "flagged_by", "is_active", "disabled_reason",
    "disabled_at", "disabled_by", "reported_progress", "approved_progress", "last_update_at",
]


def _first_message(detail):
    """Plain text from a DRF error detail (dict / list / string)."""
    while isinstance(detail, (dict, list)) and detail:
        detail = next(iter(detail.values())) if isinstance(detail, dict) else detail[0]
    return str(detail)


class ItemAdminForm(forms.ModelForm):
    class Meta:
        model = Item
        fields = "__all__"

    def clean(self):
        data = super().clean()
        project, parent = data.get("project"), data.get("parent")
        if parent is not None and project is not None:
            if parent.project_id != project.pk:
                self.add_error("parent", "The master item belongs to another project.")
            elif parent.parent_id is not None:
                self.add_error("parent", "Sub-items cannot have their own sub-items.")
        return data


class ItemActionForm(ActionForm):
    reason = forms.CharField(required=False, label="Reason (for disabling)",
                             widget=forms.TextInput(attrs={"size": 40}))


@admin.register(Item)
class ItemAdmin(NoDeleteMixin, admin.ModelAdmin):
    form = ItemAdminForm
    action_form = ItemActionForm
    actions = ["disable_items", "enable_items"]
    list_display = ["name", "project", "parent", "work_status", "approved_progress", "flag", "is_active"]
    list_filter = ["work_status", "flag", "is_active"]
    search_fields = ["name", "placement"]
    raw_id_fields = ["project", "parent"]

    def get_readonly_fields(self, request, obj=None):
        fixed = ["tenant", "created_by", *ITEM_RULE_FIELDS]
        # Like the API: an item never moves to another project or master item.
        return fixed + ["project", "parent"] if obj is not None else fixed

    def save_model(self, request, obj, form, change):
        if not change:
            obj.tenant_id = obj.project.tenant_id
            obj.created_by = request.user
            super().save_model(request, obj, form, change)
            services.on_item_created(obj, request.user)
            return
        super().save_model(request, obj, form, change)
        services.on_item_edited(obj, request.user, list(form.changed_data))

    def _set_active(self, request, queryset, active):
        reason = (request.POST.get("reason") or "").strip()
        if not active and not reason:
            self.message_user(request, "Type a reason in the Reason box next to the action, then run it again.",
                              messages.ERROR)
            return
        done = 0
        for item in queryset.select_related("project", "parent"):
            try:
                services.set_item_active(item, request.user, active=active, reason=reason)
                done += 1
            except ApiValidationError as e:
                self.message_user(request, f"{item.name}: {_first_message(e.detail)}", messages.WARNING)
        if done:
            verb = "re-enabled" if active else "disabled"
            self.message_user(request, f"{done} item(s) {verb}. The change is on the project timeline.",
                              messages.SUCCESS)

    @admin.action(description="Disable selected items (type a reason first)")
    def disable_items(self, request, queryset):
        self._set_active(request, queryset, active=False)

    @admin.action(description="Re-enable selected items")
    def enable_items(self, request, queryset):
        self._set_active(request, queryset, active=True)


class PhotoInline(ViewOnlyInline):
    model = UpdatePhoto


@admin.register(ProgressUpdate)
class ProgressUpdateAdmin(ViewOnlyMixin, admin.ModelAdmin):
    """Posts come from the app only; approving and rejecting happen there too."""

    list_display = ["item", "author", "status_to", "approval_state", "visibility", "created_at"]
    list_filter = ["approval_state", "visibility"]
    search_fields = ["item__name", "remark", "author__full_name"]
    inlines = [PhotoInline]


@admin.register(Comment)
class CommentAdmin(ViewOnlyMixin, admin.ModelAdmin):
    list_display = ["author", "project", "kind", "visibility", "created_at"]
    list_filter = ["kind", "visibility"]
    search_fields = ["body", "author__full_name"]


@admin.register(ActivityLog)
class ActivityLogAdmin(ViewOnlyMixin, admin.ModelAdmin):
    """The audit trail: append-only, written by the app's business rules."""

    list_display = ["summary", "verb", "project", "actor", "visibility", "created_at"]
    list_filter = ["verb", "visibility"]
    search_fields = ["summary"]
