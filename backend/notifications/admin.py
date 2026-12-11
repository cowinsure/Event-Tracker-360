from django.contrib import admin

from core.admin import NoDeleteMixin, ViewOnlyMixin

from .models import Device, Notification


@admin.register(Notification)
class NotificationAdmin(ViewOnlyMixin, admin.ModelAdmin):
    """Sent by the app; read here to check whether someone was told."""

    list_display = ["title", "recipient", "kind", "read_at", "created_at"]
    list_filter = ["kind"]
    search_fields = ["title", "recipient__full_name", "recipient__phone"]


@admin.register(Device)
class DeviceAdmin(NoDeleteMixin, admin.ModelAdmin):
    """Phones registered for push. Untick Is active for a lost or sold phone."""

    list_display = ["user", "platform", "is_active", "last_seen_at"]
    list_filter = ["is_active", "platform"]
    search_fields = ["user__full_name", "user__phone"]
    readonly_fields = ["user", "token", "platform", "last_seen_at"]

    def has_add_permission(self, request):
        return False  # devices register themselves from the app
