from rest_framework.pagination import PageNumberPagination


class StandardPagination(PageNumberPagination):
    page_size = 50
    page_size_query_param = "page_size"
    max_page_size = 200


class LargePagination(PageNumberPagination):
    """For lists the app syncs in bulk (e.g. all items of a project)."""

    page_size = 500
    page_size_query_param = "page_size"
    max_page_size = 1000
