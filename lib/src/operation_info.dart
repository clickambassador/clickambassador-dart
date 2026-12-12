/// What the API document says about one operation. The generated `operations` map is the table
/// every call is routed by.
class OperationInfo {
  const OperationInfo({
    required this.id,
    required this.method,
    required this.path,
    required this.audience,
    required this.scopes,
    required this.pathParameters,
    required this.queryParameters,
    required this.hasBody,
    required this.mutates,
    required this.idempotent,
    required this.destructive,
    required this.movesMoney,
    required this.supportsDryRun,
    required this.isPublic,
  });

  /// Dot-case id, for example `campaigns.create`.
  final String id;
  final String method;

  /// Path template under the base URL, for example `/api/v1/campaigns/{id}`.
  final String path;

  /// `business`, `creator` or `any`.
  final String audience;

  /// Scopes the token must hold.
  final List<String> scopes;
  final List<String> pathParameters;
  final List<String> queryParameters;
  final bool hasBody;
  final bool mutates;

  /// Repeating the same input lands on the same state.
  final bool idempotent;
  final bool destructive;

  /// Needs `money:write` and counts against the token's daily cap.
  final bool movesMoney;
  final bool supportsDryRun;

  /// Needs no credentials.
  final bool isPublic;
}
