import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'env_stub.dart' if (dart.library.io) 'env_io.dart';
import 'errors.dart';
import 'generated/operations.dart';
import 'operation_info.dart';
import 'pagination.dart';
import 'version.dart';

/// Per-call settings. Everything is optional.
class RequestOptions {
  const RequestOptions(
      {this.idempotencyKey,
      this.apiKey,
      this.timeout,
      this.maxRetries,
      this.headers = const {}});

  /// Sent as `Idempotency-Key` on a mutating call. Left null, a fresh key is generated per call
  /// (and reused for its retries).
  final String? idempotencyKey;

  /// Use this token for this call instead of the client's (for example a campaign's conversion secret).
  final String? apiKey;
  final Duration? timeout;
  final int? maxRetries;

  /// Extra request headers, for example `{'Accept': 'text/csv'}`.
  final Map<String, String> headers;
}

/// A successful answer before it is decoded.
class ApiResponse {
  const ApiResponse(
      {required this.statusCode, required this.headers, required this.body});

  final int statusCode;

  /// Header names in lower case.
  final Map<String, String> headers;

  /// The body as text (JSON, or CSV for the reports).
  final String body;

  String? get requestId =>
      headers['x-request-id'] ?? headers['request-id'] ?? headers['cf-ray'];

  /// True when the API answered a dry run: nothing was changed.
  bool get isDryRun => headers['x-dry-run'] == 'true';

  /// True when the API replayed the stored result of an earlier call with the same Idempotency-Key.
  bool get isIdempotentReplay => headers['idempotency-replayed'] == 'true';

  /// The body parsed as JSON.
  Object? get json => jsonDecode(body);

  /// Parses the body and builds a typed value from it. A body that does not have the expected
  /// shape is a [DecodingException].
  T decode<T>(T Function(Map<String, dynamic> json) build) {
    try {
      return build(jsonDecode(body) as Map<String, dynamic>);
    } catch (e) {
      throw DecodingException(
          message: 'Could not decode the response: $e',
          status: statusCode,
          requestId: requestId);
    }
  }
}

/// How a list is walked page after page.
enum PaginationStyle { offset, page }

/// The Click Ambassador API client.
///
/// ```dart
/// final client = ClickAmbassador(); // token from CLICKAMBASSADOR_API_KEY
/// final business = ClickAmbassador(apiKey: 'ca_org_…'); // acts inside one organization
/// final creator = ClickAmbassador(apiKey: 'ca_cre_…'); // acts as one creator
/// ```
///
/// Operations are grouped by resource (`client.campaigns.create(...)`,
/// `client.creator.campaigns.list()`, `client.public.campaigns.list()`); [request] reaches any
/// operation by id. Call [close] when done.
class ClickAmbassador {
  /// [apiKey] is an organization token (`ca_org_…`) or a personal creator token (`ca_cre_…`); it
  /// defaults to the `CLICKAMBASSADOR_API_KEY` environment variable where the platform has one.
  /// The public marketplace reads need none. [baseUrl] defaults to `CLICKAMBASSADOR_BASE_URL`,
  /// then `https://clickambassador.com`.
  ClickAmbassador({
    String? apiKey,
    String? baseUrl,
    this.timeout = const Duration(seconds: 30),
    this.maxRetries = 2,
    this.backoffBase = const Duration(milliseconds: 500),
    http.Client? httpClient,
  })  : apiKey =
            _nonEmpty(apiKey ?? environmentVariable('CLICKAMBASSADOR_API_KEY')),
        baseUrl = (_nonEmpty(baseUrl ??
                    environmentVariable('CLICKAMBASSADOR_BASE_URL')) ??
                defaultBaseUrl)
            .replaceFirst(RegExp(r'/+$'), ''),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  static const String defaultBaseUrl = 'https://clickambassador.com';

  final String? apiKey;
  final String baseUrl;

  /// Time allowed for one attempt.
  final Duration timeout;

  /// Retries after the first attempt on 429, 5xx and network errors.
  final int maxRetries;

  /// Base of the exponential backoff between retries.
  final Duration backoffBase;

  final http.Client _http;
  final bool _ownsHttp;
  final Random _random = Random.secure();

  static String? _nonEmpty(String? s) => (s == null || s.isEmpty) ? null : s;

  /// Closes the HTTP client, unless you passed your own.
  void close() {
    if (_ownsHttp) _http.close();
  }

  /// Calls any operation by its id with one flat set of parameters: path parameters, query
  /// parameters and body fields together, as the API's operations index names them. Returns the
  /// decoded JSON body.
  ///
  /// ```dart
  /// final me = await client.request('me.get');
  /// final page = await client.request('campaigns.list', params: {'status': 'active', 'limit': 50});
  /// ```
  Future<Object?> request(String operationId,
      {Map<String, Object?> params = const {},
      bool dryRun = false,
      RequestOptions? options}) async {
    final response = await rawRequest(operationId,
        params: params, dryRun: dryRun, options: options);
    return response.decode((json) => json);
  }

  /// Like [request] but returns the undecoded answer: status, headers and body text (use it with
  /// `headers: {'Accept': 'text/csv'}` for the CSV reports).
  Future<ApiResponse> rawRequest(String operationId,
      {Map<String, Object?> params = const {},
      bool dryRun = false,
      RequestOptions? options}) {
    final op = _operation(operationId);
    final rest = Map<String, Object?>.of(params);
    final path = <String, String>{};
    for (final name in op.pathParameters) {
      if (rest[name] == null) {
        throw InvalidException(
            code: 'invalid',
            message: '$operationId needs the path parameter `$name`');
      }
      path[name] = '${rest.remove(name)}';
    }
    final query = <String, String?>{};
    for (final name in op.queryParameters) {
      if (rest.containsKey(name)) query[name] = rest.remove(name)?.toString();
    }
    if (rest.isNotEmpty && !op.hasBody) {
      throw InvalidException(
          code: 'invalid',
          message:
              '$operationId takes no parameter named ${(rest.keys.toList()..sort()).join(', ')}');
    }
    return execute(operationId,
        path: path,
        query: query,
        body: op.hasBody ? rest : null,
        dryRun: dryRun,
        options: options);
  }

  OperationInfo _operation(String id) {
    final op = operations[id];
    if (op == null) {
      throw InvalidException(
          code: 'invalid', message: 'Unknown operation id: $id');
    }
    return op;
  }

  /// Sends one operation: builds the request, adds the token and the Idempotency-Key, retries and
  /// maps errors. The generated resource methods call this; prefer them or [request].
  Future<ApiResponse> execute(
    String operationId, {
    Map<String, String> path = const {},
    Map<String, String?> query = const {},
    Object? body,
    bool dryRun = false,
    RequestOptions? options,
  }) async {
    final op = _operation(operationId);
    var resolved = op.path;
    path.forEach((name, value) =>
        resolved = resolved.replaceAll('{$name}', Uri.encodeComponent(value)));
    final queryParameters = <String, String>{
      for (final e in query.entries)
        if (e.value != null) e.key: e.value!,
      if (dryRun) 'dry_run': 'true',
    };
    var uri = Uri.parse('$baseUrl$resolved');
    if (queryParameters.isNotEmpty) {
      uri = uri.replace(queryParameters: queryParameters);
    }

    final token = options?.apiKey ?? apiKey;
    final idempotencyKey =
        op.mutates ? (options?.idempotencyKey ?? _uuid()) : null;
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': 'clickambassador-dart/$sdkVersion',
      if (token != null) 'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
      if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
      ...?options?.headers,
    };
    final encoded = body == null ? null : jsonEncode(body);

    // A retry is safe only when repeating cannot act twice: a read, or a call the server deduplicates by key.
    final retryable = !op.mutates || op.idempotent || idempotencyKey != null;
    final retries = retryable ? max(0, options?.maxRetries ?? maxRetries) : 0;
    for (var attempt = 0;; attempt++) {
      http.Response response;
      try {
        final request = http.Request(op.method, uri)..headers.addAll(headers);
        if (encoded != null) request.body = encoded;
        response = await http.Response.fromStream(await _http.send(request))
            .timeout(options?.timeout ?? timeout);
      } on ClickAmbassadorException {
        rethrow;
      } catch (e) {
        if (attempt < retries) {
          await _wait(attempt, null);
          continue;
        }
        throw ConnectionException(message: 'The request did not complete: $e');
      }
      final answer = ApiResponse(
          statusCode: response.statusCode,
          headers: response.headers,
          body: response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return answer;
      }

      final seconds = num.tryParse(response.headers['retry-after'] ?? '');
      final retryAfter = seconds == null
          ? null
          : Duration(milliseconds: (seconds * 1000).round());
      Object? parsed;
      try {
        parsed = jsonDecode(response.body);
      } on FormatException {
        parsed = null;
      }
      final transient = response.statusCode == 429 ||
          (response.statusCode >= 500 && response.statusCode != 501);
      if (transient && attempt < retries) {
        await _wait(attempt, retryAfter);
        continue;
      }
      throw ClickAmbassadorException.fromResponse(
          status: response.statusCode,
          body: parsed,
          requestId: answer.requestId,
          retryAfter: retryAfter);
    }
  }

  /// Every item of a paginated list, fetched page by page as the stream is listened to.
  Stream<T> paginate<T>(
    String operationId, {
    Map<String, String> path = const {},
    Map<String, String?> query = const {},
    required PaginationStyle style,
    required T Function(Object? item) item,
    RequestOptions? options,
  }) async* {
    final q = Map<String, String?>.of(query);
    var offset = int.tryParse(q['offset'] ?? '') ?? 0;
    var page = int.tryParse(q['page'] ?? '') ?? 1;
    while (true) {
      if (style == PaginationStyle.offset) {
        q['offset'] = '$offset';
      } else {
        q['page'] = '$page';
      }
      final response =
          await execute(operationId, path: path, query: q, options: options);
      final result =
          response.decode((json) => ListPage<T>.fromJson(json, item));
      yield* Stream.fromIterable(result.data);
      final count = result.data.length;
      final info = result.pagination;
      if (count == 0) return;
      if (info.hasMore != null) {
        if (!info.hasMore!) return;
      } else if (info.total != null) {
        if ((info.offset ?? offset) + count >= info.total!) return;
      } else if (info.limit != null && count < info.limit!) {
        return;
      }
      offset += count;
      page += 1;
    }
  }

  /// Waits `Retry-After` when the server names it, otherwise exponential backoff with jitter.
  Future<void> _wait(int attempt, Duration? retryAfter) {
    final backoff = min(8000, backoffBase.inMilliseconds * pow(2, attempt)) *
        (0.5 + _random.nextDouble() / 2);
    final wait = retryAfter ?? Duration(milliseconds: backoff.round());
    return Future<void>.delayed(wait > const Duration(seconds: 60)
        ? const Duration(seconds: 60)
        : wait);
  }

  /// A random version 4 UUID.
  String _uuid() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}
