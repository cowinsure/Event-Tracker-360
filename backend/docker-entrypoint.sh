#!/bin/sh
# Prepares the database and static files, then runs the given command (gunicorn by default).
set -e

if [ "${SKIP_MIGRATE:-0}" != "1" ]; then
  python manage.py migrate --noinput
fi

# Into the shared volume that nginx serves at /static/.
python manage.py collectstatic --noinput --verbosity 0

# Optional first-run admin: set all three DJANGO_SUPERUSER_* variables.
if [ -n "${DJANGO_SUPERUSER_PHONE:-}" ] && [ -n "${DJANGO_SUPERUSER_PASSWORD:-}" ]; then
  python manage.py shell -c "
import os
from accounts.models import User
phone = os.environ['DJANGO_SUPERUSER_PHONE']
if not User.objects.filter(phone=phone).exists():
    User.objects.create_superuser(phone=phone, password=os.environ['DJANGO_SUPERUSER_PASSWORD'],
                                  full_name=os.environ.get('DJANGO_SUPERUSER_NAME', 'Admin'))
    print('Created admin', phone)
"
fi

exec "$@"
