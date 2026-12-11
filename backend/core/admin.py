"""Shared admin building blocks.

SiteLog never deletes records: they are disabled with a reason so history,
costs and the audit trail stay complete. The admin enforces that here rather
than relying on operators remembering it.
"""

from django.contrib import admin


class NoDeleteMixin:
    """Removes the Delete button and the "Delete selected" action, even for superusers."""

    def has_delete_permission(self, request, obj=None):
        return False


class NoDeleteInline(NoDeleteMixin, admin.TabularInline):
    """Inline table without delete checkboxes. Rows are disabled with "Is active" instead."""

    extra = 0


class ViewOnlyMixin(NoDeleteMixin):
    """Records created only by the app's business rules (posts, comments, the activity log)."""

    def has_add_permission(self, request, obj=None):
        return False

    def has_change_permission(self, request, obj=None):
        return False


class ViewOnlyInline(ViewOnlyMixin, admin.TabularInline):
    extra = 0
