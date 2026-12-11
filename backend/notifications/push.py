"""Firebase Cloud Messaging sender.

Install `firebase-admin` and set FIREBASE_CREDENTIALS_FILE to a service-account
JSON to send real pushes. Without them pushes are only logged, so development
and tests need no Firebase project.
"""

import logging

from django.conf import settings

logger = logging.getLogger(__name__)
_app = None
_unavailable = False


def _get_app():
    global _app, _unavailable
    if _app is not None or _unavailable:
        return _app
    path = settings.FIREBASE_CREDENTIALS_FILE
    if not path:
        _unavailable = True
        return None
    try:
        import firebase_admin
        from firebase_admin import credentials

        _app = firebase_admin.initialize_app(credentials.Certificate(path))
    except Exception:  # missing package or bad credentials: keep the API working
        logger.exception("Firebase push disabled: could not initialise")
        _unavailable = True
    return _app


def send_push(tokens, title, body, data=None):
    tokens = [t for t in tokens if t]
    if not tokens:
        return
    app = _get_app()
    if app is None:
        logger.info("push (not sent, FCM not configured) to %d device(s): %s", len(tokens), title)
        return
    from firebase_admin import messaging

    from .models import Device

    message = messaging.MulticastMessage(
        tokens=tokens,
        notification=messaging.Notification(title=title, body=body),
        data={k: str(v) for k, v in (data or {}).items()},
    )
    response = messaging.send_each_for_multicast(message, app=app)
    dead = [
        tokens[i]
        for i, r in enumerate(response.responses)
        if not r.success and r.exception and getattr(r.exception, "code", "") in ("NOT_FOUND", "UNREGISTERED")
    ]
    if dead:
        Device.objects.filter(token__in=dead).update(is_active=False)
