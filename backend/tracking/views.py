from django.db.models import Count, Q
from django.utils.dateparse import parse_datetime
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import NotFound, ValidationError
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.response import Response

from core.choices import COMMENT_ROLES, INTERNAL_ROLES, MANAGER_ROLES, Visibility
from core.exceptions import Conflict
from core.pagination import LargePagination
from projects.access import accessible_projects, internal_projects, require_project_role

from . import services
from .models import ActivityLog, Comment, Item, ProgressUpdate
from .serializers import (
    ActivityLogSerializer,
    CommentSerializer,
    ItemSerializer,
    ProgressUpdateCreateSerializer,
    ProgressUpdateSerializer,
)


def visible_q(user, prefix=""):
    """Shared content, or anything in projects where the user is internal staff."""
    return Q(**{f"{prefix}visibility": Visibility.SHARED}) | Q(**{f"{prefix}project__in": internal_projects(user)})


def _bool_param(value):
    return str(value).lower() in ("1", "true", "yes")


def timeline_response(view, queryset):
    """Paginate an ActivityLog queryset and attach visible comment counts to embedded updates."""
    user = view.request.user
    queryset = queryset.filter(visible_q(user)).select_related(
        "actor", "item", "update__author", "update__reviewed_by", "update__item", "comment__author",
    ).prefetch_related("update__photos", "comment__mentions")
    params = view.request.query_params
    if params.get("before"):
        before = parse_datetime(params["before"])
        if before is None:
            raise ValidationError({"before": "Use an ISO-8601 datetime."})
        queryset = queryset.filter(created_at__lt=before)
    if params.get("verb"):
        queryset = queryset.filter(verb__in=params["verb"].split(","))
    page = view.paginate_queryset(queryset)
    update_ids = [log.update_id for log in page if log.update_id]
    counts = dict(
        Comment.objects.filter(update_id__in=update_ids).filter(visible_q(user))
        .values("update_id").annotate(n=Count("id")).values_list("update_id", "n")
    )
    ctx = {**view.get_serializer_context(), "comment_counts": counts}
    return view.get_paginated_response(ActivityLogSerializer(page, many=True, context=ctx).data)


class ItemViewSet(mixins.CreateModelMixin, mixins.ListModelMixin, mixins.RetrieveModelMixin,
                  mixins.UpdateModelMixin, viewsets.GenericViewSet):
    """Master items and sub-items. Never deleted: disable with a reason instead.

    List needs ?project=<id>. Filters: parent (id or 'none' for master items),
    work_status, flag, is_active, search, updated_since (ISO datetime, for sync).
    """

    serializer_class = ItemSerializer
    pagination_class = LargePagination
    http_method_names = ["get", "post", "patch", "head", "options"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return Item.objects.none()
        qs = Item.objects.filter(project__in=accessible_projects(self.request.user)).select_related(
            "project", "parent"
        ).annotate(active_children=Count("children", filter=Q(children__is_active=True)))
        if self.action != "list":
            return qs
        p = self.request.query_params
        if not p.get("project"):
            raise ValidationError({"project": "This query parameter is required."})
        qs = qs.filter(project_id=p["project"])
        if "parent" in p:
            qs = qs.filter(parent__isnull=True) if p["parent"] in ("", "none", "null") else qs.filter(parent_id=p["parent"])
        if p.get("work_status"):
            qs = qs.filter(work_status__in=p["work_status"].split(","))
        if "flag" in p:
            qs = qs.exclude(flag="") if p["flag"] == "any" else qs.filter(flag=p["flag"])
        if "is_active" in p:
            qs = qs.filter(is_active=_bool_param(p["is_active"]))
        if p.get("search"):
            qs = qs.filter(Q(name__icontains=p["search"]) | Q(placement__icontains=p["search"]))
        if p.get("updated_since"):
            since = parse_datetime(p["updated_since"])
            if since is None:
                raise ValidationError({"updated_since": "Use an ISO-8601 datetime."})
            qs = qs.filter(updated_at__gt=since)
        return qs.order_by("sort_order", "created_at")

    def create(self, request, *args, **kwargs):
        existing_id = request.data.get("id")
        if existing_id:
            existing = Item.objects.filter(pk=existing_id).select_related("project").first()
            if existing is not None:
                # Idempotent retry from the offline queue.
                require_project_role(request.user, existing.project, MANAGER_ROLES)
                return Response(self.get_serializer(existing).data, status=status.HTTP_200_OK)
        return super().create(request, *args, **kwargs)

    def perform_create(self, serializer):
        project = serializer.validated_data["project"]
        require_project_role(self.request.user, project, MANAGER_ROLES)
        item = serializer.save(tenant_id=project.tenant_id, created_by=self.request.user)
        services.on_item_created(item, self.request.user)

    def perform_update(self, serializer):
        item = serializer.instance
        require_project_role(self.request.user, item.project, MANAGER_ROLES)
        before = {f: getattr(item, f) for f in serializer.validated_data}
        item = serializer.save()
        changed = [f for f, old in before.items() if getattr(item, f) != old]
        services.on_item_edited(item, self.request.user, changed)

    def _respond(self, item):
        return Response(self.get_serializer(self.get_queryset().get(pk=item.pk)).data)

    @action(detail=True, methods=["post"])
    def deactivate(self, request, pk=None):
        """Body: {"reason": "..."} (required). The item leaves progress but stays on record."""
        item = self.get_object()
        require_project_role(request.user, item.project, MANAGER_ROLES)
        return self._respond(services.set_item_active(item, request.user, active=False,
                                                      reason=request.data.get("reason", "")))

    @action(detail=True, methods=["post"])
    def activate(self, request, pk=None):
        item = self.get_object()
        require_project_role(request.user, item.project, MANAGER_ROLES)
        return self._respond(services.set_item_active(item, request.user, active=True))

    @action(detail=True, methods=["post"])
    def flag(self, request, pk=None):
        """Body: {"flag": "warning|danger|high_priority|" , "note": "..."}; empty flag clears it."""
        item = self.get_object()
        require_project_role(request.user, item.project, INTERNAL_ROLES)
        return self._respond(services.set_item_flag(item, request.user, flag=request.data.get("flag", ""),
                                                    note=request.data.get("note", "")))

    @action(detail=True, methods=["get"])
    def timeline(self, request, pk=None):
        """This item's activity; for a master item, its sub-items' too (?include_children=false to skip)."""
        item = self.get_object()
        qs = ActivityLog.objects.filter(project_id=item.project_id)
        if item.parent_id is None and _bool_param(request.query_params.get("include_children", "true")):
            qs = qs.filter(Q(item=item) | Q(item__parent=item))
        else:
            qs = qs.filter(item=item)
        return timeline_response(self, qs)


class ProgressUpdateViewSet(mixins.CreateModelMixin, mixins.ListModelMixin, mixins.RetrieveModelMixin,
                            viewsets.GenericViewSet):
    """Photo posts. List needs ?project= or ?item= (filters: approval_state, mine=true, include_children)."""

    parser_classes = [MultiPartParser, FormParser, JSONParser]

    def get_serializer_class(self):
        return ProgressUpdateCreateSerializer if self.action == "create" else ProgressUpdateSerializer

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return ProgressUpdate.objects.none()
        user = self.request.user
        qs = ProgressUpdate.objects.filter(project__in=accessible_projects(user)).filter(visible_q(user))
        qs = qs.select_related("author", "reviewed_by", "item").prefetch_related("photos").annotate(
            visible_comment_count=Count(
                "comments",
                filter=Q(comments__visibility=Visibility.SHARED) | Q(comments__project__in=internal_projects(user)),
            )
        ).order_by("-created_at")
        if self.action != "list":
            return qs
        p = self.request.query_params
        if p.get("item"):
            if _bool_param(p.get("include_children", "false")):
                qs = qs.filter(Q(item_id=p["item"]) | Q(item__parent_id=p["item"]))
            else:
                qs = qs.filter(item_id=p["item"])
        elif p.get("project"):
            qs = qs.filter(project_id=p["project"])
        else:
            raise ValidationError({"project": "Give ?project= or ?item=."})
        if p.get("approval_state"):
            qs = qs.filter(approval_state__in=p["approval_state"].split(","))
        if _bool_param(p.get("mine", "false")):
            qs = qs.filter(author=user)
        return qs

    def create(self, request, *args, **kwargs):
        serializer = ProgressUpdateCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        v = serializer.validated_data
        item = v["item"]
        role = require_project_role(request.user, item.project, INTERNAL_ROLES)

        if v.get("id"):
            existing = ProgressUpdate.objects.filter(pk=v["id"]).first()
            if existing is not None:
                if existing.author_id != request.user.id:
                    raise Conflict("This update id is already used.")
                return Response(self._out(existing.pk), status=status.HTTP_200_OK)

        update = services.create_progress_update(
            item=item, author=request.user, role=role, remark=v["remark"], status_to=v["status_to"],
            visibility=v["visibility"], captured_at=v.get("captured_at"), latitude=v.get("latitude"),
            longitude=v.get("longitude"), photos=v["photos"], photos_in_app=v["photos_in_app"],
            update_id=v.get("id"),
        )
        return Response(self._out(update.pk), status=status.HTTP_201_CREATED)

    def _out(self, pk):
        return ProgressUpdateSerializer(self.get_queryset().get(pk=pk), context=self.get_serializer_context()).data

    def _review(self, request, approve):
        update = self.get_object()
        require_project_role(request.user, update.project, MANAGER_ROLES)
        services.review_update(update=update, reviewer=request.user, approve=approve,
                               note=request.data.get("note", ""))
        return Response(self._out(update.pk))

    @action(detail=True, methods=["post"])
    def approve(self, request, pk=None):
        return self._review(request, True)

    @action(detail=True, methods=["post"])
    def reject(self, request, pk=None):
        """Body: {"note": "why"} (required). The item goes back to in progress."""
        return self._review(request, False)


class CommentViewSet(mixins.CreateModelMixin, mixins.ListModelMixin, mixins.RetrieveModelMixin,
                     viewsets.GenericViewSet):
    """Comments, suggestions and directions. List needs ?update=, ?item= or ?project=."""

    serializer_class = CommentSerializer

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return Comment.objects.none()
        user = self.request.user
        qs = Comment.objects.filter(project__in=accessible_projects(user)).filter(visible_q(user))
        qs = qs.select_related("author").prefetch_related("mentions")
        if self.action != "list":
            return qs
        p = self.request.query_params
        if p.get("update"):
            return qs.filter(update_id=p["update"])
        if p.get("item"):
            return qs.filter(item_id=p["item"])
        if p.get("project"):
            return qs.filter(project_id=p["project"])
        raise ValidationError({"project": "Give ?update=, ?item= or ?project=."})

    def create(self, request, *args, **kwargs):
        cid = request.data.get("id")
        if cid:
            existing = self.get_queryset().filter(pk=cid, author=request.user).first()
            if existing is not None:
                return Response(self.get_serializer(existing).data, status=status.HTTP_200_OK)
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        v = serializer.validated_data
        role = require_project_role(request.user, v["project"], COMMENT_ROLES)
        update = v.get("update")
        if update is not None and not ProgressUpdate.objects.filter(pk=update.pk).filter(visible_q(request.user)).exists():
            raise NotFound("Update not found.")
        comment = services.create_comment(
            author=request.user, role=role, project=v["project"], body=v["body"], kind=v["kind"],
            visibility=v["visibility"], item=v.get("item"), update=update, mentions=v.get("mentions", []),
            comment_id=v.get("id"),
        )
        return Response(self.get_serializer(comment).data, status=status.HTTP_201_CREATED)
