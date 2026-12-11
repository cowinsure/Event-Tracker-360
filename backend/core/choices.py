from django.db import models


class Visibility(models.TextChoices):
    SHARED = "shared", "Shared with client"
    INTERNAL = "internal", "Internal only"


class Role:
    """Effective role of a user inside one project.

    ADMIN is never stored on a project membership: it is derived from being an
    owner/admin of the project's tenant.
    """

    ADMIN = "admin"
    TEAM_LEADER = "team_leader"
    FIELD_AGENT = "field_agent"
    CLIENT = "client"
    ORGANIZER = "organizer"


INTERNAL_ROLES = frozenset({Role.ADMIN, Role.TEAM_LEADER, Role.FIELD_AGENT})
MANAGER_ROLES = frozenset({Role.ADMIN, Role.TEAM_LEADER})
EXTERNAL_ROLES = frozenset({Role.CLIENT, Role.ORGANIZER})
COMMENT_ROLES = INTERNAL_ROLES | {Role.CLIENT}
