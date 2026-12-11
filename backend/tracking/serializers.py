from django.conf import settings
from django.contrib.auth import get_user_model
from rest_framework import serializers

from accounts.serializers import UserMiniSerializer
from core.choices import Visibility
from projects.access import get_project_role, is_external
from projects.models import Project

from .models import ActivityLog, Comment, CommentKind, Item, ProgressUpdate, UpdatePhoto
from .services import STATUS_INPUTS

INTERNAL_ONLY_ITEM_FIELDS = ("cost",)


def _role_for(serializer, project):
    request = serializer.context.get("request")
    return get_project_role(request.user, project) if request else None


class ItemSerializer(serializers.ModelSerializer):
    id = serializers.UUIDField(required=False, help_text="Optional client-generated id (offline create)")
    children_count = serializers.SerializerMethodField()

    class Meta:
        model = Item
        fields = [
            "id", "project", "parent", "name", "scope", "description", "design_image", "estimated_hours",
            "placement", "quantity", "unit", "weight", "cost", "directions", "sort_order",
            "work_status", "flag", "flag_note", "flagged_at", "is_active", "disabled_reason", "disabled_at",
            "reported_progress", "approved_progress", "last_update_at", "children_count",
            "created_by", "created_at", "updated_at",
        ]
        read_only_fields = [
            "work_status", "flag", "flag_note", "flagged_at", "is_active", "disabled_reason", "disabled_at",
            "reported_progress", "approved_progress", "last_update_at", "created_by", "created_at", "updated_at",
        ]

    def get_children_count(self, item):
        annotated = getattr(item, "active_children", None)
        if annotated is not None:
            return annotated
        if item.parent_id:
            return 0
        return item.children.filter(is_active=True).count()

    def validate(self, attrs):
        if self.instance is not None:
            for name in ("id", "project", "parent"):
                if name in attrs and attrs[name] != getattr(self.instance, name):
                    raise serializers.ValidationError({name: "This cannot be changed after creation."})
                attrs.pop(name, None)
            return attrs
        project, parent = attrs["project"], attrs.get("parent")
        if parent is not None:
            if parent.project_id != project.id:
                raise serializers.ValidationError({"parent": "The master item belongs to another project."})
            if parent.parent_id is not None:
                raise serializers.ValidationError({"parent": "Sub-items cannot have their own sub-items."})
        return attrs

    def to_representation(self, instance):
        data = super().to_representation(instance)
        if is_external(_role_for(self, instance.project)):
            for f in INTERNAL_ONLY_ITEM_FIELDS:
                data.pop(f, None)
        return data


class ItemMiniSerializer(serializers.ModelSerializer):
    class Meta:
        model = Item
        fields = ["id", "name", "parent", "work_status", "flag", "is_active"]


class UpdatePhotoSerializer(serializers.ModelSerializer):
    class Meta:
        model = UpdatePhoto
        fields = ["id", "image", "thumbnail", "width", "height", "captured_in_app", "captured_at"]


class ProgressUpdateSerializer(serializers.ModelSerializer):
    author = UserMiniSerializer(read_only=True)
    reviewed_by = UserMiniSerializer(read_only=True)
    item_detail = ItemMiniSerializer(source="item", read_only=True)
    photos = UpdatePhotoSerializer(many=True, read_only=True)
    comment_count = serializers.SerializerMethodField()

    class Meta:
        model = ProgressUpdate
        fields = [
            "id", "project", "item", "item_detail", "author", "remark", "status_from", "status_to",
            "approval_state", "reviewed_by", "reviewed_at", "review_note", "visibility",
            "captured_at", "latitude", "longitude", "photos", "comment_count", "created_at",
        ]
        read_only_fields = fields

    def get_comment_count(self, obj):
        if hasattr(obj, "visible_comment_count"):
            return obj.visible_comment_count
        return self.context.get("comment_counts", {}).get(obj.pk, 0)


class ProgressUpdateCreateSerializer(serializers.Serializer):
    """multipart/form-data: repeat `photos` once per file, `photos_in_app` once per photo (same order)."""

    id = serializers.UUIDField(required=False, help_text="Client-generated id; re-sending it is safe")
    item = serializers.PrimaryKeyRelatedField(queryset=Item.objects.select_related("project"))
    remark = serializers.CharField(required=False, allow_blank=True, default="")
    status_to = serializers.ChoiceField(choices=[(s, s) for s in STATUS_INPUTS], required=False, allow_blank=True,
                                        default="")
    visibility = serializers.ChoiceField(choices=Visibility.choices, default=Visibility.SHARED)
    captured_at = serializers.DateTimeField(required=False, allow_null=True)
    latitude = serializers.DecimalField(max_digits=9, decimal_places=6, required=False, allow_null=True)
    longitude = serializers.DecimalField(max_digits=9, decimal_places=6, required=False, allow_null=True)
    photos = serializers.ListField(child=serializers.ImageField(), required=False, default=list)
    photos_in_app = serializers.ListField(child=serializers.BooleanField(), required=False, default=list)

    def validate_photos(self, photos):
        cfg = settings.TRACKER
        if len(photos) > cfg["MAX_PHOTOS_PER_UPDATE"]:
            raise serializers.ValidationError(f"At most {cfg['MAX_PHOTOS_PER_UPDATE']} photos per update.")
        limit = cfg["MAX_PHOTO_MB"] * 1024 * 1024
        for p in photos:
            if p.size > limit:
                raise serializers.ValidationError(f"Each photo must be under {cfg['MAX_PHOTO_MB']} MB.")
        return photos


class CommentSerializer(serializers.ModelSerializer):
    id = serializers.UUIDField(required=False)
    author = UserMiniSerializer(read_only=True)
    project = serializers.PrimaryKeyRelatedField(queryset=Project.objects.all(), required=False)
    mentions = serializers.PrimaryKeyRelatedField(
        queryset=get_user_model().objects.all(), many=True, required=False
    )

    class Meta:
        model = Comment
        fields = ["id", "project", "item", "update", "author", "kind", "body", "visibility", "mentions",
                  "created_at"]
        read_only_fields = ["author", "created_at"]

    def validate(self, attrs):
        item, update, project = attrs.get("item"), attrs.get("update"), attrs.get("project")
        if update is not None:
            if item is not None and item.pk != update.item_id:
                raise serializers.ValidationError({"item": "Does not match the update's item."})
            project_from = update.project
        elif item is not None:
            project_from = item.project
        elif project is not None:
            project_from = project
        else:
            raise serializers.ValidationError({"project": "Give a project, item or update to comment on."})
        if project is not None and project.pk != project_from.pk:
            raise serializers.ValidationError({"project": "Does not match the item or update."})
        attrs["project"] = project_from
        if not attrs.get("body", "").strip():
            raise serializers.ValidationError({"body": "Write something."})
        attrs.setdefault("kind", CommentKind.COMMENT)
        attrs.setdefault("visibility", Visibility.SHARED)
        return attrs


class ActivityLogSerializer(serializers.ModelSerializer):
    actor = UserMiniSerializer(read_only=True)
    item_detail = ItemMiniSerializer(source="item", read_only=True)
    update = ProgressUpdateSerializer(read_only=True)
    comment = CommentSerializer(read_only=True)

    class Meta:
        model = ActivityLog
        fields = ["id", "verb", "summary", "data", "visibility", "actor", "item", "item_detail", "update",
                  "comment", "created_at"]
        read_only_fields = fields
