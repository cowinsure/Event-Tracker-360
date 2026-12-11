from rest_framework import serializers

from .models import Device, Notification


class NotificationSerializer(serializers.ModelSerializer):
    class Meta:
        model = Notification
        fields = ["id", "project", "kind", "title", "body", "data", "read_at", "created_at"]
        read_only_fields = fields


class DeviceSerializer(serializers.ModelSerializer):
    class Meta:
        model = Device
        fields = ["id", "token", "platform", "is_active", "last_seen_at"]
        read_only_fields = ["id", "is_active", "last_seen_at"]
        extra_kwargs = {"token": {"validators": []}}  # re-registering the same token is an upsert
