import shutil
import tempfile
import uuid
from decimal import Decimal
from io import BytesIO

from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from PIL import Image
from rest_framework.test import APITestCase

from accounts.models import Tenant, TenantMembership, TenantRole, User
from notifications.models import Notification
from projects.models import Project, ProjectMembership, ProjectRole
from tracking.models import ActivityLog, ApprovalState, Item, ProgressUpdate, WorkStatus

MEDIA = tempfile.mkdtemp()


def photo(name="p.jpg"):
    buf = BytesIO()
    Image.new("RGB", (800, 600), (200, 80, 40)).save(buf, format="JPEG")
    return SimpleUploadedFile(name, buf.getvalue(), content_type="image/jpeg")


@override_settings(MEDIA_ROOT=MEDIA)
class TrackingTestBase(APITestCase):
    @classmethod
    def tearDownClass(cls):
        super().tearDownClass()
        shutil.rmtree(MEDIA, ignore_errors=True)

    def setUp(self):
        self.tenant = Tenant.objects.create(name="Acme Events")
        self.owner = self._user("+10000000001", "Owner")
        self.tl = self._user("+10000000002", "Tina Leader")
        self.fa = self._user("+10000000003", "Field Agent")
        self.client_user = self._user("+10000000004", "Client Person")
        self.organizer = self._user("+10000000005", "Organizer Person")
        TenantMembership.objects.create(tenant=self.tenant, user=self.owner, role=TenantRole.OWNER)
        self.fa_membership = TenantMembership.objects.create(tenant=self.tenant, user=self.fa)
        TenantMembership.objects.create(tenant=self.tenant, user=self.tl)
        self.project = Project.objects.create(tenant=self.tenant, name="Expo Stall A", status="active")
        for user, role in [(self.tl, ProjectRole.TEAM_LEADER), (self.fa, ProjectRole.FIELD_AGENT),
                           (self.client_user, ProjectRole.CLIENT), (self.organizer, ProjectRole.ORGANIZER)]:
            ProjectMembership.objects.create(project=self.project, user=user, role=role)

    def _user(self, phone, name):
        return User.objects.create_user(phone=phone, password="pass-12345", full_name=name)

    def as_(self, user):
        self.client.force_authenticate(user)
        return self.client

    def make_item(self, name, parent=None, weight=1, **extra):
        res = self.as_(self.tl).post("/api/items/", {
            "project": str(self.project.id), "parent": str(parent) if parent else None, "name": name,
            "weight": weight, **extra,
        }, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        return res.data["id"]

    def post_update(self, user, item_id, status_to="", remark="", photos=0, **extra):
        data = {"item": item_id, "remark": remark, "status_to": status_to, **extra}
        if photos:
            data["photos"] = [photo(f"p{i}.jpg") for i in range(photos)]
            data["photos_in_app"] = ["true"] * photos
        return self.as_(user).post("/api/updates/", data, format="multipart")

    def progress(self, item_id=None):
        if item_id is None:
            self.project.refresh_from_db()
            return self.project.reported_progress, self.project.approved_progress
        item = Item.objects.get(pk=item_id)
        return item.reported_progress, item.approved_progress


class ProgressRollupTests(TrackingTestBase):
    def test_weighted_subitems_roll_up_after_approval(self):
        booth = self.make_item("Photo booth")
        wall = self.make_item("Board wall 10x10", parent=booth, weight=3)
        lights = self.make_item("Lights 3 pcs", parent=booth, weight=1)

        res = self.post_update(self.fa, lights, "completed", "All 3 lights fixed", photos=2)
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(res.data["approval_state"], ApprovalState.PENDING)
        self.assertEqual(Item.objects.get(pk=lights).work_status, WorkStatus.SUBMITTED)
        self.assertEqual(self.progress(booth), (Decimal("25.00"), Decimal("0.00")))
        self.assertEqual(Item.objects.get(pk=booth).work_status, WorkStatus.IN_PROGRESS)

        res = self.as_(self.tl).post(f"/api/updates/{res.data['id']}/approve/", {}, format="json")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(self.progress(booth), (Decimal("25.00"), Decimal("25.00")))
        self.assertEqual(self.progress(), (Decimal("25.00"), Decimal("25.00")))

        # A second master item (no sub-items) halves the project figure.
        self.make_item("Carpet")
        self.assertEqual(self.progress(), (Decimal("12.50"), Decimal("12.50")))

        # Team leader completes the wall: approved immediately, booth completes.
        res = self.post_update(self.tl, wall, "completed", "Wall done", photos=1)
        self.assertEqual(res.data["approval_state"], ApprovalState.APPROVED)
        booth_item = Item.objects.get(pk=booth)
        self.assertEqual(booth_item.work_status, WorkStatus.COMPLETED)
        self.assertEqual(booth_item.approved_progress, Decimal("100.00"))

        # Adding a new sub-item later reduces the master's progress again.
        self.make_item("Paint area", parent=booth, weight=4)
        self.assertEqual(self.progress(booth), (Decimal("50.00"), Decimal("50.00")))
        self.assertEqual(Item.objects.get(pk=booth).work_status, WorkStatus.IN_PROGRESS)

    def test_disabled_item_leaves_progress_but_needs_reason(self):
        a = self.make_item("Stage")
        b = self.make_item("Cutout")
        self.post_update(self.tl, a, "completed", "done", photos=1)
        self.assertEqual(self.progress(), (Decimal("50.00"), Decimal("50.00")))

        res = self.as_(self.tl).post(f"/api/items/{b}/deactivate/", {}, format="json")
        self.assertEqual(res.status_code, 400)
        res = self.as_(self.tl).post(f"/api/items/{b}/deactivate/", {"reason": "Client dropped it"}, format="json")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertFalse(res.data["is_active"])
        self.assertEqual(self.progress(), (Decimal("100.00"), Decimal("100.00")))
        self.assertTrue(Item.objects.filter(pk=b).exists())  # never hard-deleted
        self.assertTrue(ActivityLog.objects.filter(item_id=b, verb="item_deactivated").exists())

        res = self.post_update(self.fa, b, remark="still here?")
        self.assertEqual(res.status_code, 400)

    def test_master_status_comes_from_subitems(self):
        booth = self.make_item("Booth")
        self.make_item("Wall", parent=booth)
        res = self.post_update(self.tl, booth, "completed", "done", photos=1)
        self.assertEqual(res.status_code, 400)
        self.assertIn("status_to", res.data)
        # Photos and remarks on the master are still fine.
        res = self.post_update(self.fa, booth, remark="Overall view", photos=1)
        self.assertEqual(res.status_code, 201, res.data)

    def test_subitems_cannot_nest(self):
        booth = self.make_item("Booth")
        wall = self.make_item("Wall", parent=booth)
        res = self.as_(self.tl).post("/api/items/", {"project": str(self.project.id), "parent": wall,
                                                     "name": "Too deep"}, format="json")
        self.assertEqual(res.status_code, 400)


class StatusRulesTests(TrackingTestBase):
    def test_completion_needs_photo_and_status_change_needs_remark(self):
        item = self.make_item("Sofa")
        self.assertEqual(self.post_update(self.fa, item, "completed", "done").status_code, 400)
        self.assertEqual(self.post_update(self.fa, item, "in_progress", "").status_code, 400)
        self.assertEqual(self.post_update(self.fa, item).status_code, 400)  # empty post
        self.assertEqual(self.post_update(self.fa, item, "in_progress", "Started").status_code, 201)

    def test_reject_returns_item_and_notifies_author(self):
        item = self.make_item("Glass table")
        with self.captureOnCommitCallbacks(execute=True):
            upd = self.post_update(self.fa, item, "completed", "placed", photos=1).data
        self.assertTrue(Notification.objects.filter(recipient=self.tl, kind="approval_requested").exists())

        res = self.as_(self.tl).post(f"/api/updates/{upd['id']}/reject/", {}, format="json")
        self.assertEqual(res.status_code, 400)  # note required
        with self.captureOnCommitCallbacks(execute=True):
            res = self.as_(self.tl).post(f"/api/updates/{upd['id']}/reject/", {"note": "Glass is cracked"},
                                         format="json")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(Item.objects.get(pk=item).work_status, WorkStatus.IN_PROGRESS)
        self.assertTrue(Notification.objects.filter(recipient=self.fa, kind="rejected").exists())
        # Reviewing twice is a conflict.
        res = self.as_(self.tl).post(f"/api/updates/{upd['id']}/approve/", {}, format="json")
        self.assertEqual(res.status_code, 409)

    def test_field_agent_cannot_approve_or_reopen(self):
        item = self.make_item("Chair")
        upd = self.post_update(self.fa, item, "completed", "placed", photos=1).data
        self.assertEqual(self.as_(self.fa).post(f"/api/updates/{upd['id']}/approve/").status_code, 403)
        self.as_(self.tl).post(f"/api/updates/{upd['id']}/approve/")
        self.assertEqual(self.post_update(self.fa, item, "in_progress", "redo").status_code, 403)
        res = self.post_update(self.tl, item, "in_progress", "Client wants it moved")
        self.assertEqual(res.status_code, 201, res.data)
        self.assertTrue(ActivityLog.objects.filter(item_id=item, verb="status_reversed").exists())

    def test_resubmission_supersedes_pending(self):
        item = self.make_item("Banner")
        first = self.post_update(self.fa, item, "completed", "v1", photos=1).data
        self.post_update(self.fa, item, "in_progress", "fixing a crease")
        self.assertEqual(ProgressUpdate.objects.get(pk=first["id"]).approval_state, ApprovalState.SUPERSEDED)
        self.assertEqual(self.as_(self.tl).post(f"/api/updates/{first['id']}/approve/").status_code, 409)

    def test_offline_retry_is_idempotent(self):
        item = self.make_item("Lights")
        uid = str(uuid.uuid4())
        r1 = self.post_update(self.fa, item, remark="hour 1", photos=1, id=uid)
        r2 = self.post_update(self.fa, item, remark="hour 1", photos=1, id=uid)
        self.assertEqual((r1.status_code, r2.status_code), (201, 200))
        self.assertEqual(ProgressUpdate.objects.filter(pk=uid).count(), 1)
        self.assertEqual(len(r2.data["photos"]), 1)
        self.assertTrue(r2.data["photos"][0]["thumbnail"])


class AccessTests(TrackingTestBase):
    def test_client_sees_only_shared_content_and_no_cost(self):
        item = self.make_item("Stage", cost="1500.00")
        self.post_update(self.fa, item, remark="public progress", photos=1)
        self.post_update(self.tl, item, remark="internal note: vendor late", visibility="internal")
        self.as_(self.tl).post("/api/comments/", {"item": item, "body": "internal", "visibility": "internal"},
                               format="json")

        c = self.as_(self.client_user)
        res = c.get(f"/api/items/{item}/")
        self.assertNotIn("cost", res.data)
        res = c.get("/api/updates/", {"item": item})
        self.assertEqual([u["remark"] for u in res.data["results"]], ["public progress"])
        res = c.get(f"/api/items/{item}/timeline/")
        self.assertTrue(all(e["visibility"] == "shared" for e in res.data["results"]))
        self.assertFalse(any("cost" in e["summary"] for e in res.data["results"]))
        res = c.get(f"/api/projects/{self.project.id}/")
        self.assertNotIn("budget", res.data)
        self.assertEqual(res.data["my_role"], "client")

        # Team sees everything, including the cost.
        self.assertEqual(self.as_(self.tl).get(f"/api/items/{item}/").data["cost"], "1500.00")
        self.assertEqual(self.as_(self.tl).get("/api/updates/", {"item": item}).data["count"], 2)

    def test_client_can_comment_but_not_post_progress(self):
        item = self.make_item("Stage")
        self.assertEqual(self.post_update(self.client_user, item, remark="hi").status_code, 403)
        with self.captureOnCommitCallbacks(execute=True):
            res = self.as_(self.client_user).post("/api/comments/", {
                "item": item, "kind": "suggestion", "body": "Make the logo bigger", "visibility": "internal",
            }, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(res.data["visibility"], "shared")  # clients can't write internal notes
        self.assertTrue(Notification.objects.filter(recipient=self.tl, kind="comment").exists())

    def test_organizer_is_view_only(self):
        item = self.make_item("Stage")
        o = self.as_(self.organizer)
        self.assertEqual(o.get(f"/api/projects/{self.project.id}/dashboard/").status_code, 200)
        self.assertEqual(o.post("/api/comments/", {"item": item, "body": "x"}, format="json").status_code, 403)
        self.assertEqual(o.patch(f"/api/items/{item}/", {"name": "y"}, format="json").status_code, 403)

    def test_disabling_staff_cuts_access_at_once(self):
        self.assertEqual(self.as_(self.fa).get(f"/api/projects/{self.project.id}/").status_code, 200)
        res = self.as_(self.owner).post(f"/api/memberships/{self.fa_membership.id}/disable/",
                                        {"reason": "Left company"}, format="json")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(self.as_(self.fa).get(f"/api/projects/{self.project.id}/").status_code, 404)
        self.assertEqual(self.as_(self.fa).get("/api/projects/").data["count"], 0)

    def test_outsider_gets_404(self):
        stranger = self._user("+19999999999", "Stranger")
        self.assertEqual(self.as_(stranger).get(f"/api/projects/{self.project.id}/").status_code, 404)
        item = self.make_item("Stage")
        self.assertEqual(self.as_(stranger).get(f"/api/items/{item}/").status_code, 404)

    def test_item_timeline_includes_subitems(self):
        booth = self.make_item("Booth")
        wall = self.make_item("Wall", parent=booth)
        self.post_update(self.fa, wall, "in_progress", "framing")
        res = self.as_(self.client_user).get(f"/api/items/{booth}/timeline/")
        verbs = [e["verb"] for e in res.data["results"]]
        self.assertIn("status_changed", verbs)
        self.assertEqual(verbs.count("item_created"), 2)
