from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from django.core.exceptions import ValidationError
from django.forms.models import BaseInlineFormSet
from django.utils import timezone

from core.admin import NoDeleteInline, NoDeleteMixin

from .models import Tenant, TenantMembership, TenantRole, User


@admin.register(User)
class UserAdmin(NoDeleteMixin, BaseUserAdmin):
    """Accounts are never deleted: untick Active to block someone from signing in."""

    ordering = ["full_name"]
    list_display = ["full_name", "phone", "email", "is_active", "is_staff"]
    list_filter = ["is_active", "is_staff", "is_superuser"]
    search_fields = ["full_name", "phone", "email"]
    fieldsets = (
        (None, {"fields": ("phone", "password")}),
        ("Profile", {"fields": ("full_name", "email", "avatar")}),
        ("Permissions", {"fields": ("is_active", "is_staff", "is_superuser", "groups", "user_permissions")}),
        ("Dates", {"fields": ("last_login", "date_joined")}),
    )
    add_fieldsets = ((None, {"classes": ("wide",), "fields": ("phone", "full_name", "password1", "password2")}),)


class OwnerRequiredFormSet(BaseInlineFormSet):
    """A company must always have at least one active owner (the app enforces the same)."""

    def clean(self):
        super().clean()
        if any(self.errors):
            return
        owners = [
            f for f in self.forms
            if f.cleaned_data and f.cleaned_data.get("user")
            and f.cleaned_data.get("role") == TenantRole.OWNER and f.cleaned_data.get("is_active", True)
        ]
        if not owners:
            raise ValidationError("A company needs at least one active owner. Add a row with role “Owner” "
                                  "(or keep an existing owner active).")


class MembershipInline(NoDeleteInline):
    model = TenantMembership
    fk_name = "tenant"
    formset = OwnerRequiredFormSet
    raw_id_fields = ["user"]
    readonly_fields = ["disabled_at", "disabled_by"]
    fields = ["user", "role", "title", "is_active", "disabled_reason", "disabled_at", "disabled_by"]


@admin.register(Tenant)
class TenantAdmin(NoDeleteMixin, admin.ModelAdmin):
    """Event companies. Untick Is active to suspend a whole company."""

    list_display = ["name", "phone", "currency", "is_active", "created_at"]
    list_filter = ["is_active"]
    search_fields = ["name"]
    inlines = [MembershipInline]

    def save_formset(self, request, form, formset, change):
        now = timezone.now()
        for m in formset.save(commit=False):
            if m.is_active:
                m.disabled_reason, m.disabled_at, m.disabled_by = "", None, None
            elif m.disabled_at is None:
                m.disabled_at, m.disabled_by = now, request.user
            m.save()
        formset.save_m2m()
