import logging

from .models import Device, Notification
from .push import send_push

logger = logging.getLogger(__name__)


def notify(recipients, *, project=None, kind, title, body="", data=None, exclude=None):
    """Create in-app notifications and push them. Never raises: a push failure must not undo work."""
    excluded = {u.pk for u in (exclude or []) if u is not None}
    users = {u.pk: u for u in recipients if u is not None and u.pk not in excluded}
    if not users:
        return
    data = dict(data or {})
    if project is not None:
        data.setdefault("project_id", str(project.pk))
    Notification.objects.bulk_create(
        [Notification(recipient=u, project=project, kind=kind, title=title, body=body, data=data)
         for u in users.values()]
    )
    try:
        tokens = list(Device.objects.filter(user_id__in=users.keys(), is_active=True).values_list("token", flat=True))
        send_push(tokens, title, body, {**data, "kind": kind})
    except Exception:
        logger.exception("push failed")
