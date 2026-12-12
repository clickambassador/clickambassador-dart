import 'dart:convert';
import 'dart:io';

import 'package:clickambassador/clickambassador.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// One canned answer of the mock HTTP client.
class Reply {
  Reply(
      {this.status = 200,
      this.body = const <String, Object?>{},
      this.headers = const {},
      this.error});

  final int status;
  final Object? body;
  final Map<String, String> headers;
  final Object? error;
}

/// A client whose HTTP layer answers from [replies] in order (the last one repeats) and records
/// every request in [requests].
ClickAmbassador mockClient(List<Reply> replies, List<http.Request> requests,
    {String? apiKey = 'ca_org_test'}) {
  var next = 0;
  final mock = MockClient((request) async {
    requests.add(request);
    final reply = replies[next < replies.length ? next : replies.length - 1];
    next++;
    if (reply.error != null) throw reply.error!;
    final body =
        reply.body is String ? reply.body as String : jsonEncode(reply.body);
    return http.Response(body, reply.status,
        headers: {'content-type': 'application/json', ...reply.headers});
  });
  return ClickAmbassador(
      apiKey: apiKey,
      baseUrl: 'https://api.test',
      backoffBase: Duration.zero,
      maxRetries: 2,
      httpClient: mock);
}

final Map<String, dynamic> _fixtures =
    jsonDecode(File('test/fixtures/operations.json').readAsStringSync())
        as Map<String, dynamic>;

/// The request and response the generator derived from the API document for one operation
/// (test/fixtures/operations.json), served by a mock HTTP client.
class Fixture {
  Fixture(this.id) : spec = _fixtures[id] as Map<String, dynamic> {
    client = mockClient(
        [Reply(status: spec['status'] as int, body: spec['response'])],
        requests);
  }

  final String id;
  final Map<String, dynamic> spec;
  final List<http.Request> requests = [];
  late final ClickAmbassador client;

  /// The example request body.
  Object? get body => spec['body'];

  /// The one request that was sent must be the one the API document describes.
  void verify() {
    expect(requests, hasLength(1));
    final request = requests.single;
    expect(request.method, spec['method']);
    var path = spec['path'] as String;
    (spec['pathParams'] as Map<String, dynamic>)
        .forEach((name, value) => path = path.replaceAll('{$name}', '$value'));
    expect(request.url.path, path);
    final query = (spec['query'] as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, '$v'));
    expect(request.url.queryParameters, query);
    if (spec['body'] != null) {
      expect(jsonDecode(request.body), spec['body']);
    } else {
      expect(request.body, isEmpty);
    }
    expect(request.headers.containsKey('Idempotency-Key'),
        spec['method'] != 'GET');
  }
}
