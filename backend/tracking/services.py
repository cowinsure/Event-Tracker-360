"""Business rules for items, progress updates, approvals and comments.

Views stay thin: every state change goes through a function here, which
validates it, records it in the ActivityLog, recalculates progress and sends
notifications after the transaction commits.
"""

import uuid
from collections import defaultdict
from decimal import Decimal

from django.db import transaction
from django.utils import timezone
from rest_framework.exceptions import PermissionDenied, ValidationError

from core.choices import EXTERNAL_ROLES, INTERNAL_ROLES, MANAGER_ROLES, Visibility
from core.exceptions import Conflict
from notifications.models import NotificationKind
from notifications.services import notify
from projects.access import get_project_role, project_leaders
from projects.models import Project

from .models import (
    ActivityLog,
    ApprovalState,
    Comment,
    Flag,
    Item,
    ProgressUpdate,
    UpdatePhoto,
    Verb,
    WorkStatus,
)

ZERO = Decimal("0")
HUNDRED = Decimal("100")
CENT = Decimal("0.01")


# --------------------------------------------------------------------------- activity log

def log_activity(project, verb, summary, *, actor=None, item=None, update=None, comment=None,
                 data=None, visibility=Visibility.SHARED):
    return ActivityLog.objects.create(
        tenant_id=project.tenant_id, project=project, item=item, update=update, comment=comment,
        actor=actor, verb=verb, summary=summary[:500], data=data or {}, visibility=visibility,
    )


# --------------------------------------------------------------------------- progress roll-up

def _leaf_values(item):
    reported = HUNDRED if item.work_status in (WorkStatus.SUBMITTED, WorkStatus.COMPLETED) else ZERO
    approved = HUNDRED if item.work_status == WorkStatus.COMPLETED else ZERO
    return reported, approved


def _weighted(pairs):
    total = sum((w for w, _ in pairs), ZERO)
    if total <= 0:
        return ZERO
    return (sum((w * v for w, v in pairs), ZERO) / total).quantize(CENT)


def derive_status(statuses):
    statuses = set(statuses)
    if statuses == {WorkStatus.COMPLETED}:
        return WorkStatus.COMPLETED
    if statuses <= {WorkStatus.SUBMITTED, WorkStatus.COMPLETED}:
        return WorkStatus.SUBMITTED
    if statuses == {WorkStatus.NOT_STARTED}:
        return WorkStatus.NOT_STARTED
    return WorkStatus.IN_PROGRESS


def recalculate_progress(project):
    """Recompute every item's and the project's progress from item statuses.

    Recomputing the whole project is simple and cheap (hundreds of rows), and
    it can never drift the way incremental updates can.
    """
    items = list(Item.objects.filter(project=project))
    children = defaultdict(list)
    for it in items:
        if it.parent_id:
            children[it.parent_id].append(it)

    now = timezone.now()
    dirty = []

    def apply(it, reported, approved, status=None):
        changed = False
        if it.reported_progress != reported:
            it.reported_progress = reported
            changed = True
        if it.approved_progress != approved:
            it.approved_progress = approved
            changed = True
        if status is not None and it.work_status != status:
            it.work_status = status
            changed = True
        if changed:
            it.updated_at = now
            dirty.append(it)

    masters = [it for it in items if it.parent_id is None]
    for master in masters:
        kids = children.get(master.id, [])
        for kid in kids:
            apply(kid, *_leaf_values(kid))
        active_kids = [k for k in kids if k.is_active]
        if active_kids:
            apply(
                master,
                _weighted([(k.weight, k.reported_progress) for k in active_kids]),
                _weighted([(k.weight, k.approved_progress) for k in active_kids]),
                derive_status(k.work_status for k in active_kids),
            )
        else:
            apply(master, *_leaf_values(master))

    if dirty:
        Item.objects.bulk_update(dirty, ["reported_progress", "approved_progress", "work_status", "updated_at"])

    active_masters = [m for m in masters if m.is_active]
    reported = _weighted([(m.weight, m.reported_progress) for m in active_masters])
    approved = _weighted([(m.weight, m.approved_progress) for m in active_masters])
    if project.reported_progress != reported or project.approved_progress != approved:
        Project.objects.filter(pk=project.pk).update(
            reported_progress=reported, approved_progress=approved, updated_at=now
        )
        project.reported_progress, project.approved_progress = reported, approved


# --------------------------------------------------------------------------- items

def _item_label(item):
    return f"{item.parent.name} › {item.name}" if item.parent_id else item.name


def on_item_created(item, actor):
    kind = "Sub-item" if item.parent_id else "Item"
    log_activity(item.project, Verb.ITEM_CREATED, f"{kind} added: {_item_label(item)}", actor=actor, item=item)
    recalculate_progress(item.project)


INTERNAL_ITEM_FIELDS = {"cost"}


def on_item_edited(item, actor, changed_fields):
    if not changed_fields:
        return
    public = sorted(set(changed_fields) - INTERNAL_ITEM_FIELDS)
    if public:
        log_activity(item.project, Verb.ITEM_UPDATED, f"{_item_label(item)} edited: {', '.join(public)}",
                     actor=actor, item=item, data={"fields": public})
    if set(changed_fields) & INTERNAL_ITEM_FIELDS:
        log_activity(item.project, Verb.ITEM_UPDATED, f"{_item_label(item)}: cost changed", actor=actor, item=item,
                     data={"fields": ["cost"], "cost": str(item.cost) if item.cost is not None else None},
                     visibility=Visibility.INTERNAL)
    if "weight" in changed_fields:
        recalculate_progress(item.project)


@transaction.atomic
def set_item_active(item, actor, *, active, reason=""):
    item = Item.objects.select_for_update(of=("self",)).select_related("project", "parent").get(pk=item.pk)
    reason = (reason or "").strip()
    if item.is_active == active:
        raise ValidationError({"detail": "The item is already %s." % ("active" if active else "disabled")})
    if active:
        if item.parent_id and not item.parent.is_active:
            raise ValidationError({"detail": "Re-enable the master item first."})
        item.is_active = True
        item.disabled_reason, item.disabled_at, item.disabled_by = "", None, None
        verb, summary = Verb.ITEM_ACTIVATED, f"Re-enabled: {_item_label(item)}"
    else:
        if not reason:
            raise ValidationError({"reason": "Say why the item is being disabled (it is kept for cost records)."})
        item.is_active = False
        item.disabled_reason, item.disabled_at, item.disabled_by = reason, timezone.now(), actor
        verb, summary = Verb.ITEM_DEACTIVATED, f"Disabled: {_item_label(item)}. Reason: {reason}"
    item.save()
    log_activity(item.project, verb, summary, actor=actor, item=item, data={"reason": reason} if reason else {})
    recalculate_progress(item.project)
    return item


@transaction.atomic
def set_item_flag(item, actor, *, flag, note=""):
    if flag not in Flag.values:
        raise ValidationError({"flag": f"Use one of: {', '.join(v or 'none' for v in Flag.values)}."})
    item = Item.objects.select_for_update(of=("self",)).select_related("project", "parent").get(pk=item.pk)
    item.flag = flag
    item.flag_note = (note or "").strip()[:255] if flag else ""
    item.flagged_at = timezone.now() if flag else None
    item.flagged_by = actor if flag else None
    item.save()
    label = Flag(flag).label if flag else "cleared"
    summary = f"{_item_label(item)} flagged: {label}" + (f" ({item.flag_note})" if item.flag_note else "")
    log_activity(item.project, Verb.ITEM_FLAGGED, summary, actor=actor, item=item,
                 data={"flag": flag, "note": item.flag_note})
    return item


# --------------------------------------------------------------------------- progress updates

STATUS_INPUTS = (WorkStatus.NOT_STARTED, WorkStatus.IN_PROGRESS, WorkStatus.COMPLETED)


@transaction.atomic
def create_progress_update(*, item, author, role, remark="", status_to="", visibility=Visibility.SHARED,
                           captured_at=None, latitude=None, longitude=None, photos=(), photos_in_app=(),
                           update_id=None):
    if role not in INTERNAL_ROLES:
        raise PermissionDenied("Only the project team can post progress.")
    item = Item.objects.select_for_update(of=("self",)).select_related("project", "parent").get(pk=item.pk)
    project = item.project
    remark = (remark or "").strip()
    photos = list(photos)
    now = timezone.now()

    if not item.is_active:
        raise ValidationError({"item": "This item is disabled. Re-enable it before posting progress."})
    if not status_to and not remark and not photos:
        raise ValidationError({"detail": "Add a remark or at least one photo."})

    status_from = item.work_status
    new_status = None
    approval = ApprovalState.NOT_REQUIRED
    reviewed_by = reviewed_at = None

    if status_to:
        if status_to not in STATUS_INPUTS:
            raise ValidationError({"status_to": f"Use one of: {', '.join(STATUS_INPUTS)}."})
        if item.children.filter(is_active=True).exists():
            raise ValidationError({"status_to": "This item's status comes from its sub-items. "
                                                "Update the sub-items instead."})
        if not remark:
            raise ValidationError({"remark": "A remark is required when changing status."})
        if status_to == WorkStatus.COMPLETED:
            if status_from == WorkStatus.COMPLETED:
                raise ValidationError({"status_to": "The item is already completed."})
            if not photos:
                raise ValidationError({"photos": "Completion needs at least one photo as evidence."})
            if role in MANAGER_ROLES:
                new_status, approval, reviewed_by, reviewed_at = WorkStatus.COMPLETED, ApprovalState.APPROVED, author, now
            else:
                new_status, approval = WorkStatus.SUBMITTED, ApprovalState.PENDING
        else:
            if status_to == status_from:
                raise ValidationError({"status_to": "The item already has this status."})
            if status_from == WorkStatus.COMPLETED and role not in MANAGER_ROLES:
                raise PermissionDenied("Only a team leader can reopen a completed item.")
            if status_to == WorkStatus.NOT_STARTED and role not in MANAGER_ROLES:
                raise PermissionDenied("Only a team leader can reset an item to not started.")
            new_status = status_to
        # A new status change replaces any submission still waiting for review.
        ProgressUpdate.objects.filter(item=item, approval_state=ApprovalState.PENDING).update(
            approval_state=ApprovalState.SUPERSEDED, updated_at=now
        )

    update = ProgressUpdate.objects.create(
        id=update_id or uuid.uuid4(), tenant_id=project.tenant_id, project=project, item=item, author=author,
        remark=remark, status_from=status_from if new_status else "", status_to=new_status or "",
        approval_state=approval, reviewed_by=reviewed_by, reviewed_at=reviewed_at, visibility=visibility,
        captured_at=captured_at, latitude=latitude, longitude=longitude,
    )
    in_app = list(photos_in_app)
    for i, f in enumerate(photos):
        UpdatePhoto.objects.create(
            update=update, image=f, captured_in_app=bool(in_app[i]) if i < len(in_app) else False,
            captured_at=captured_at,
        )

    item.last_update_at = now
    fields = ["last_update_at", "updated_at"]
    if new_status:
        item.work_status = new_status
        fields.append("work_status")
    item.save(update_fields=fields)

    label = _item_label(item)
    data = {"photos": len(photos)}
    if new_status:
        data.update({"from": status_from, "to": new_status})
    if new_status is None:
        verb, summary = Verb.UPDATE_POSTED, f"Progress on {label}"
    elif approval == ApprovalState.PENDING:
        verb, summary = Verb.COMPLETION_SUBMITTED, f"{label} submitted as complete, awaiting approval"
    elif status_from == WorkStatus.COMPLETED:
        verb, summary = Verb.STATUS_REVERSED, f"{label} reopened: completed → {WorkStatus(new_status).label}"
    else:
        verb = Verb.STATUS_CHANGED
        summary = f"{label}: {WorkStatus(status_from).label} → {WorkStatus(new_status).label}"
    log_activity(project, verb, summary, actor=author, item=item, update=update, data=data, visibility=visibility)

    if new_status:
        recalculate_progress(project)
    if approval == ApprovalState.PENDING:
        transaction.on_commit(lambda: notify(
            project_leaders(project), project=project, kind=NotificationKind.APPROVAL_REQUESTED,
            title=f"Approval needed: {label}", body=f"{author.full_name}: {remark[:120]}",
            data={"item_id": str(item.pk), "update_id": str(update.pk)}, exclude=[author],
        ))
    return update


@transaction.atomic
def review_update(*, update, reviewer, approve, note=""):
    update = ProgressUpdate.objects.select_for_update().get(pk=update.pk)
    note = (note or "").strip()
    if update.approval_state != ApprovalState.PENDING:
        raise Conflict(f"This update is already {update.get_approval_state_display().lower()}.")
    if not approve and not note:
        raise ValidationError({"note": "Say why the completion is rejected."})
    item = Item.objects.select_for_update(of=("self",)).select_related("project", "parent").get(pk=update.item_id)
    if item.work_status != WorkStatus.SUBMITTED or not item.is_active:
        raise Conflict("The item is no longer awaiting approval.")

    now = timezone.now()
    update.approval_state = ApprovalState.APPROVED if approve else ApprovalState.REJECTED
    update.reviewed_by, update.reviewed_at, update.review_note = reviewer, now, note
    update.save()
    item.work_status = WorkStatus.COMPLETED if approve else WorkStatus.IN_PROGRESS
    item.last_update_at = now
    item.save(update_fields=["work_status", "last_update_at", "updated_at"])

    label = _item_label(item)
    if approve:
        verb, summary = Verb.COMPLETION_APPROVED, f"{label} approved as complete"
    else:
        verb, summary = Verb.COMPLETION_REJECTED, f"{label} rejected: {note}"
    log_activity(item.project, verb, summary, actor=reviewer, item=item, update=update, data={"note": note})
    recalculate_progress(item.project)

    author = update.author
    transaction.on_commit(lambda: notify(
        [author], project=item.project,
        kind=NotificationKind.APPROVED if approve else NotificationKind.REJECTED,
        title=f"{label} {'approved' if approve else 'rejected'}", body=note[:200],
        data={"item_id": str(item.pk), "update_id": str(update.pk)}, exclude=[reviewer],
    ))
    return update


# --------------------------------------------------------------------------- comments

@transaction.atomic
def create_comment(*, author, role, project, body, kind, visibility, item=None, update=None,
                   mentions=(), comment_id=None):
    if role in EXTERNAL_ROLES:
        visibility = Visibility.SHARED  # clients can't write internal notes
    if update is not None:
        if update.visibility == Visibility.INTERNAL:
            visibility = Visibility.INTERNAL  # replies to internal posts stay internal
        item = update.item
    comment = Comment.objects.create(
        id=comment_id or uuid.uuid4(), tenant_id=project.tenant_id, project=project, item=item, update=update,
        author=author, kind=kind, body=body.strip(), visibility=visibility,
    )
    # Only mention people who can see the comment.
    allowed = []
    for user in mentions:
        r = get_project_role(user, project)
        if r is None or (visibility == Visibility.INTERNAL and r not in INTERNAL_ROLES):
            continue
        allowed.append(user)
    comment.mentions.set(allowed)

    where = _item_label(item) if item else project.name
    log_activity(project, Verb.COMMENT_ADDED, f"{author.full_name} on {where}: {comment.body[:200]}",
                 actor=author, item=item, update=update, comment=comment, data={"kind": kind},
                 visibility=visibility)

    recipients = set()
    if update is not None:
        recipients.add(update.author)
    if role in EXTERNAL_ROLES:
        recipients.update(project_leaders(project))
    data = {"comment_id": str(comment.pk)}
    if item:
        data["item_id"] = str(item.pk)
    if update:
        data["update_id"] = str(update.pk)
    others = [u for u in recipients if u.pk not in {m.pk for m in allowed}]
    title = f"{author.full_name} commented on {where}"
    transaction.on_commit(lambda: (
        notify(allowed, project=project, kind=NotificationKind.MENTION,
               title=f"{author.full_name} mentioned you", body=comment.body[:200], data=data, exclude=[author]),
        notify(others, project=project, kind=NotificationKind.COMMENT, title=title, body=comment.body[:200],
               data=data, exclude=[author]),
    ))
    return comment
