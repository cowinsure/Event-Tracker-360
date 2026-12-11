from rest_framework.test import APITestCase

from accounts.models import TenantMembership


class AuthAndTenantTests(APITestCase):
    def test_register_login_with_formatted_phone_and_create_tenant(self):
        res = self.client.post("/api/auth/register/", {
            "phone": "+1 (555) 010-2000", "full_name": "Reza", "password": "strong-pass-1",
        }, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(res.data["user"]["phone"], "+15550102000")

        res = self.client.post("/api/auth/token/", {"phone": "+1 555 010 2000", "password": "strong-pass-1"},
                               format="json")
        self.assertEqual(res.status_code, 200, res.data)
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {res.data['access']}")

        res = self.client.post("/api/tenants/", {"name": "My Events Co"}, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(res.data["my_role"], "owner")

        # Add a staff member, then a project (single tenant: no header needed).
        res = self.client.post("/api/memberships/", {
            "phone": "+15550103000", "full_name": "Field Guy", "password": "temp-pass-9", "role": "member",
        }, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        res = self.client.post("/api/projects/", {"name": "Auto Expo"}, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        self.assertEqual(res.data["my_role"], "admin")

        res = self.client.get("/api/auth/me/")
        self.assertEqual(res.data["memberships"][0]["role"], "owner")

    def _owner_with_company_and_project(self):
        # Local-format number, as people type it on their phone.
        self.client.post("/api/auth/register/", {"phone": "01960000001", "full_name": "Owner",
                                                 "password": "strong-pass-1"}, format="json")
        token = self.client.post("/api/auth/token/", {"phone": "01960000001", "password": "strong-pass-1"},
                                 format="json").data["access"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        self.client.post("/api/tenants/", {"name": "Running Things"}, format="json")
        return self.client.post("/api/projects/", {"name": "Expo"}, format="json").data["id"]

    def test_weak_temporary_password_is_a_clear_400_not_a_crash(self):
        pid = self._owner_with_company_and_project()
        for weak in ("12345678", "password", "abc"):
            res = self.client.post("/api/memberships/", {"phone": "01710000002", "full_name": "Staff One",
                                                         "password": weak, "role": "member"}, format="json")
            self.assertEqual(res.status_code, 400, weak)
            self.assertIn("password", res.data)
            res = self.client.post(f"/api/projects/{pid}/members/", {
                "phone": "01710000003", "full_name": "Field One", "password": weak, "role": "field_agent",
            }, format="json")
            self.assertEqual(res.status_code, 400, weak)
            self.assertIn("password", res.data)

    def test_add_staff_and_project_member_with_local_numbers(self):
        pid = self._owner_with_company_and_project()
        res = self.client.post("/api/memberships/", {"phone": "01710000002", "full_name": "Staff One",
                                                     "password": "site-2026", "role": "member"}, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        # Same person onto a project: already has a login, so no password needed.
        res = self.client.post(f"/api/projects/{pid}/members/", {"phone": "01710000002", "full_name": "Staff One",
                                                                 "role": "field_agent"}, format="json")
        self.assertEqual(res.status_code, 201, res.data)
        res = self.client.post(f"/api/projects/{pid}/members/", {
            "phone": "01710000004", "full_name": "New Leader", "password": "site-2026", "role": "team_leader",
        }, format="json")
        self.assertEqual(res.status_code, 201, res.data)

    def test_last_owner_cannot_be_disabled_or_demoted(self):
        self.client.post("/api/auth/register/", {"phone": "+15550109000", "full_name": "A",
                                                 "password": "strong-pass-1"}, format="json")
        token = self.client.post("/api/auth/token/", {"phone": "+15550109000", "password": "strong-pass-1"},
                                 format="json").data["access"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
        self.client.post("/api/tenants/", {"name": "Solo"}, format="json")
        me = TenantMembership.objects.get()
        res = self.client.patch(f"/api/memberships/{me.id}/", {"role": "member"}, format="json")
        self.assertEqual(res.status_code, 400)
