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
