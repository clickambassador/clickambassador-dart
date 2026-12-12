/// One entry of `error.details`: which input field failed and why.
class ErrorDetail {
  const ErrorDetail({required this.path, required this.message});

  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

/// Every failure this package throws. Catch a subclass for one kind
/// (`on NotFoundException`), or this class for all of them.
class ClickAmbassadorException implements Exception {
  const ClickAmbassadorException({
    required this.code,
    required this.message,
    this.status,
    this.details = const [],
    this.requestId,
    this.retryAfter,
  });

  /// `error.code` as the API sent it (`not_found`, `invalid`, ...), or `connection` / `decoding`
  /// for failures raised locally.
  final String code;

  /// HTTP status; null when the request never got an answer.
  final int? status;
  final String message;

  /// Field errors of an `invalid` answer.
  final List<ErrorDetail> details;

  /// Value of the response's request id header, when the API sent one.
  final String? requestId;

  /// How long the API asked to wait (`Retry-After`), on `rate_limited`.
  final Duration? retryAfter;

  @override
  String toString() {
    final out = StringBuffer('ClickAmbassadorException($code');
    if (status != null) out.write(', status $status');
    out.write('): $message');
    for (final d in details) {
      out.write('\n  $d');
    }
    if (requestId != null) out.write(' [request $requestId]');
    return out.toString();
  }

  /// Builds the typed exception for an error answer.
  factory ClickAmbassadorException.fromResponse({
    required int status,
    required Object? body,
    String? requestId,
    Duration? retryAfter,
  }) {
    var code = _codeForStatus(status);
    var message = 'HTTP $status';
    var details = const <ErrorDetail>[];
    final error = body is Map ? body['error'] : null;
    if (error is Map && error['code'] is String) {
      code = error['code'] as String;
      message = error['message']?.toString() ?? message;
      final raw = error['details'];
      if (raw is List) {
        details = [
          for (final d in raw)
            if (d is Map)
              ErrorDetail(
                  path: '${d['path'] ?? ''}', message: '${d['message'] ?? ''}'),
        ];
      }
    }
    T make<T>(
            T Function(
                    {required String code,
                    required String message,
                    int? status,
                    List<ErrorDetail> details,
                    String? requestId,
                    Duration? retryAfter})
                f) =>
        f(
            code: code,
            message: message,
            status: status,
            details: details,
            requestId: requestId,
            retryAfter: retryAfter);
    switch (code) {
      case 'unauthorized':
        return make(UnauthorizedException.new);
      case 'forbidden':
        return make(ForbiddenException.new);
      case 'not_found':
        return make(NotFoundException.new);
      case 'invalid':
        return make(InvalidException.new);
      case 'conflict':
        return make(ConflictException.new);
      case 'rate_limited':
        return make(RateLimitedException.new);
      case 'unsupported':
        return make(UnsupportedException.new);
      case 'internal':
        return make(InternalException.new);
      default:
        return make(ClickAmbassadorException.new);
    }
  }

  // Used when something other than the API (a proxy, a gateway) answered.
  static String _codeForStatus(int status) {
    switch (status) {
      case 401:
        return 'unauthorized';
      case 403:
        return 'forbidden';
      case 404:
        return 'not_found';
      case 409:
        return 'conflict';
      case 422:
        return 'invalid';
      case 429:
        return 'rate_limited';
      case 501:
        return 'unsupported';
      default:
        return status >= 500 ? 'internal' : 'unknown';
    }
  }
}

/// 401: no token, or one that is unknown, revoked or expired.
class UnauthorizedException extends ClickAmbassadorException {
  const UnauthorizedException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 403: missing scope, wrong audience, role too low, or the daily cap is reached.
class ForbiddenException extends ClickAmbassadorException {
  const ForbiddenException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 404: no such thing, or it belongs to another organization or creator.
class NotFoundException extends ClickAmbassadorException {
  const NotFoundException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 422: the input fails its schema or the domain rejects it; see [details].
class InvalidException extends ClickAmbassadorException {
  const InvalidException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 409: the state machine refuses, or an Idempotency-Key was reused for another request.
class ConflictException extends ClickAmbassadorException {
  const ConflictException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 429: too many requests this minute; see [retryAfter].
class RateLimitedException extends ClickAmbassadorException {
  const RateLimitedException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 501: the platform cannot do it.
class UnsupportedException extends ClickAmbassadorException {
  const UnsupportedException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// 500: a fault on the API's side.
class InternalException extends ClickAmbassadorException {
  const InternalException(
      {required super.code,
      required super.message,
      super.status,
      super.details,
      super.requestId,
      super.retryAfter});
}

/// The request never got an answer: network failure or timeout.
class ConnectionException extends ClickAmbassadorException {
  const ConnectionException({required super.message})
      : super(code: 'connection');
}

/// The answer did not match the type this package expected.
class DecodingException extends ClickAmbassadorException {
  const DecodingException(
      {required super.message, super.status, super.requestId})
      : super(code: 'decoding');
}
