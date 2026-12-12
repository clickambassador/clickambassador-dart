/// The `pagination` object of a list answer. The API has three shapes (offset with `total`, offset
/// with `hasMore`, and `page` with `hasMore`); the fields a list does not send are null.
class PageInfo {
  const PageInfo(
      {this.limit,
      this.offset,
      this.total,
      this.hasMore,
      this.page,
      this.pageSize});

  factory PageInfo.fromJson(Map<String, dynamic> json) => PageInfo(
        limit: (json['limit'] as num?)?.toInt(),
        offset: (json['offset'] as num?)?.toInt(),
        total: (json['total'] as num?)?.toInt(),
        hasMore: json['hasMore'] as bool?,
        page: (json['page'] as num?)?.toInt(),
        pageSize: (json['pageSize'] as num?)?.toInt(),
      );

  final int? limit;
  final int? offset;
  final int? total;
  final bool? hasMore;
  final int? page;
  final int? pageSize;
}

/// One page of a list.
class ListPage<T> {
  const ListPage({required this.data, required this.pagination});

  factory ListPage.fromJson(
          Map<String, dynamic> json, T Function(Object? item) item) =>
      ListPage(
        data: (json['data'] as List<dynamic>).map(item).toList(),
        pagination:
            PageInfo.fromJson(json['pagination'] as Map<String, dynamic>),
      );

  final List<T> data;
  final PageInfo pagination;
}
