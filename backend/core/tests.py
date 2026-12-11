"""The admin panel enforces the same rules as the app: nothing is deleted, the
audit trail is read-only, and edits go through the business rules."""

from html.parser import HTMLParser

from django.contrib import admin
from django.test import RequestFactory, TestCase
from django.urls import reverse

from accounts.models import Tenant, TenantMembership, TenantRole, User
from projects.models import Project, ProjectMembership, ProjectRole
from tracking.models import ActivityLog, Comment, Item, ProgressUpdate, Verb, WorkStatus
from notifications.models import Notification

OUR_APPS = {"accounts", "directory", "projects", "tracking", "notifications"}


class _FormReader(HTMLParser):
    """Collects the values a browser would submit for the page's main form."""

    def __init__(self):
        super().__init__()
        self.data, self._select, self._textarea = {}, None, None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        name = a.get("name")
        if tag == "input" and name and a.get("type") not in ("submit", "button", "file", "image"):
            if a.get("type") in ("checkbox", "radio"):
                if "checked" in a:
                    self.data[name] = a.get("value", "on")
            else:
                self.data[name] = a.get("value", "")
        elif tag == "select" and name:
            self._select = name
            self.data.setdefault(name, "")
        elif tag == "option" and self._select and "selected" in a:
            self.data[self._select] = a.get("value", "")
        elif tag == "textarea" and name:
            self._textarea = name
            self.data[name] = ""

    def handle_endtag(self, tag):
        if tag == "select":
            self._select = None
        if tag == "textarea":
            self._textarea = None

    def handle_data(self, data):
        if self._textarea:
            self.data[self._textarea] += data.lstrip("\n") if not self.data[self._textarea] else data


def form_data(response):
    reader = _FormReader()
    reader.feed(response.content.decode())
    reader.data.pop("csrfmiddlewaretoken", None)
    return reader.data


class AdminHardeningTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        cls.op = User.objects.create_superuser(phone="+15550001000", password="unused-pass-123", full_name="Operator")
        cls.owner = User.objects.create_user(phone="+15550001001", password="unused-pass-123", full_name="Owner")
        cls.agent = User.objects.create_user(phone="+15550001002", password="unused-pass-123", full_name="Agent")
        cls.tenant = Tenant.objects.create(name="Co")
        TenantMembership.objects.create(tenant=cls.tenant, user=cls.owner, role=TenantRole.OWNER)
        cls.project = Project.objects.create(tenant=cls.tenant, name="Pavilion")
        cls.booth = Item.objects.create(tenant=cls.tenant, project=cls.project, name="Booth")

    def setUp(self):
        self.client.force_login(self.op)

    def url(self, obj, view="change"):
        return reverse(f"admin:{obj._meta.app_label}_{obj._meta.model_name}_{view}",
                       args=[obj.pk] if view in ("change", "delete") else [])

    # ------------------------------------------------------------ nothing is deleted

    def test_no_delete_on_any_sitelog_record(self):
        request = RequestFactory().get("/admin/")
        request.user = self.op
        for model, model_admin in admin.site._registry.items():
            if model._meta.app_label not in OUR_APPS:
                continue
            with self.subTest(model=model.__name__):
                self.assertFalse(model_admin.has_delete_permission(request))
                self.assertNotIn("delete_selected", model_admin.get_actions(request))
                for inline in model_admin.get_inline_instances(request):
                    if inline.model.__name__ != "ProjectContact":  # card rows may be removed, as in the app
                        self.assertFalse(inline.has_delete_permission(request), inline.model.__name__)

    def test_delete_page_is_refused(self):
        self.assertEqual(self.client.get(self.url(self.booth, "delete")).status_code, 403)
        self.assertTrue(Item.objects.filter(pk=self.booth.pk).exists())

    def test_audit_trail_posts_comments_and_notifications_are_view_only(self):
        request = RequestFactory().get("/admin/")
        request.user = self.op
        for model in (ActivityLog, ProgressUpdate, Comment, Notification):
            with self.subTest(model=model.__name__):
                model_admin = admin.site._registry[model]
                self.assertFalse(model_admin.has_add_permission(request))
                self.assertFalse(model_admin.has_change_permission(request))
                self.assertEqual(self.client.get(reverse(
                    f"admin:{model._meta.app_label}_{model._meta.model_name}_add")).status_code, 403)

    # ------------------------------------------------------------ items go through the rules

    def test_item_edit_is_logged_and_status_cannot_be_changed(self):
        page = self.client.get(self.url(self.booth))
        data = form_data(page)
        self.assertNotIn("work_status", data, "status must be read-only in the admin")
        self.assertNotIn("is_active", data)
        data.update({"name": "Photo booth", "work_status": WorkStatus.COMPLETED})
        response = self.client.post(self.url(self.booth), data)
        self.assertEqual(response.status_code, 302, response.content[:3000])

        self.booth.refresh_from_db()
        self.assertEqual(self.booth.name, "Photo booth")
        self.assertEqual(self.booth.work_status, WorkStatus.NOT_STARTED)
        log = ActivityLog.objects.get(item=self.booth, verb=Verb.ITEM_UPDATED)
        self.assertEqual(log.actor, self.op)
        self.assertIn("name", log.data["fields"])

    def test_item_added_in_admin_takes_the_project_company_and_is_logged(self):
        data = form_data(self.client.get(reverse("admin:tracking_item_add")))
        data.update({"project": str(self.project.pk), "name": "Stage"})
        response = self.client.post(reverse("admin:tracking_item_add"), data)
        self.assertEqual(response.status_code, 302, response.content[:3000])
        stage = Item.objects.get(name="Stage")
        self.assertEqual(stage.tenant_id, self.tenant.pk)
        self.assertEqual(stage.created_by, self.op)
        self.assertTrue(ActivityLog.objects.filter(item=stage, verb=Verb.ITEM_CREATED).exists())

    def test_item_parent_must_be_a_master_item_of_the_same_project(self):
        other = Project.objects.create(tenant=self.tenant, name="Other")
        foreign = Item.objects.create(tenant=self.tenant, project=other, name="Foreign")
        data = form_data(self.client.get(reverse("admin:tracking_item_add")))
        data.update({"project": str(self.project.pk), "parent": str(foreign.pk), "name": "Wall"})
        response = self.client.post(reverse("admin:tracking_item_add"), data)
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "The master item belongs to another project.")
        self.assertFalse(Item.objects.filter(name="Wall").exists())

    def test_disable_action_needs_a_reason_and_records_it(self):
        changelist = reverse("admin:tracking_item_changelist")
        base = {"action": "disable_items", "_selected_action": [str(self.booth.pk)], "index": "0"}

        self.client.post(changelist, {**base, "reason": ""})
        self.booth.refresh_from_db()
        self.assertTrue(self.booth.is_active)

        self.client.post(changelist, {**base, "reason": "Client dropped the booth"})
        self.booth.refresh_from_db()
        self.assertFalse(self.booth.is_active)
        self.assertEqual(self.booth.disabled_reason, "Client dropped the booth")
        self.assertEqual(self.booth.disabled_by, self.op)
        self.assertTrue(ActivityLog.objects.filter(item=self.booth, verb=Verb.ITEM_DEACTIVATED).exists())

        self.client.post(changelist, {**base, "action": "enable_items", "reason": ""})
        self.booth.refresh_from_db()
        self.assertTrue(self.booth.is_active)

    # ------------------------------------------------------------ companies keep an owner

    def test_company_cannot_lose_its_last_owner(self):
        data = form_data(self.client.get(self.url(self.tenant)))
        row = next(k[: -len("-role")] for k, v in data.items() if k.endswith("-role") and v == TenantRole.OWNER)
        data[f"{row}-role"] = TenantRole.MEMBER
        response = self.client.post(self.url(self.tenant), data)
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "at least one active owner")
        self.assertTrue(TenantMembership.objects.filter(tenant=self.tenant, role=TenantRole.OWNER).exists())

    def test_disabling_staff_records_who_and_when(self):
        staff = TenantMembership.objects.create(tenant=self.tenant, user=self.agent)
        data = form_data(self.client.get(self.url(self.tenant)))
        row = next(k[: -len("-id")] for k, v in data.items() if k.endswith("-id") and v == str(staff.pk))
        data.pop(f"{row}-is_active", None)  # untick
        data[f"{row}-disabled_reason"] = "Left the company"
        self.assertEqual(self.client.post(self.url(self.tenant), data).status_code, 302)
        staff.refresh_from_db()
        self.assertFalse(staff.is_active)
        self.assertEqual(staff.disabled_by, self.op)
        self.assertIsNotNone(staff.disabled_at)

    # ------------------------------------------------------------ project members

    def test_project_member_added_in_admin_joins_the_company_and_is_logged(self):
        data = form_data(self.client.get(self.url(self.project)))
        prefix = "memberships"
        n = int(data[f"{prefix}-TOTAL_FORMS"])
        data.update({f"{prefix}-TOTAL_FORMS": str(n + 1), f"{prefix}-{n}-user": str(self.agent.pk),
                     f"{prefix}-{n}-role": ProjectRole.FIELD_AGENT, f"{prefix}-{n}-is_active": "on",
                     f"{prefix}-{n}-project": str(self.project.pk)})
        response = self.client.post(self.url(self.project), data)
        self.assertEqual(response.status_code, 302, response.content[:3000])

        pm = ProjectMembership.objects.get(project=self.project, user=self.agent)
        self.assertEqual(pm.added_by, self.op)
        self.assertTrue(TenantMembership.objects.filter(tenant=self.tenant, user=self.agent, is_active=True).exists())
        self.assertTrue(ActivityLog.objects.filter(project=self.project, verb=Verb.MEMBER_ADDED).exists())

    def test_project_progress_is_read_only(self):
        data = form_data(self.client.get(self.url(self.project)))
        self.assertNotIn("approved_progress", data)
        self.assertNotIn("reported_progress", data)
