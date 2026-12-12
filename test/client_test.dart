import 'dart:convert';

import 'package:clickambassador/clickambassador.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'fixture.dart';

Map<String, Object?> error(String code) => {
      'error': {
        'code': code,
        'message': 'no',
        'details': [
          {'path': 'name', 'message': 'Required'}
        ]
      }
    };

void main() {
  late List<http.Request> requests;
  setUp(() => requests = []);

  final emptyPage = {
    'data': <Object?>[],
    'pagination': {'limit': 25, 'offset': 0, 'total': 0}
  };

  test('sends the token and User-Agent, and no Idempotency-Key on reads',
      () async {
    final client = mockClient([Reply(body: emptyPage)], requests);
    await client.campaigns.list(status: 'active');
    final request = requests.single;
    expect(request.url.toString(),
        'https://api.test/api/v1/campaigns?status=active');
    expect(request.headers['Authorization'], 'Bearer ca_org_test');
    expect(request.headers['User-Agent'], 'clickambassador-dart/$sdkVersion');
    expect(request.headers.containsKey('Idempotency-Key'), isFalse);
  });

  test('a mutation gets one Idempotency-Key, kept across retries', () async {
    final client = mockClient([
      Reply(status: 503, body: error('internal')),
      Reply(error: http.ClientException('connection lost')),
      Reply(body: {
        'data': {'marked': 1}
      }),
    ], requests);
    await client.rawRequest('notifications.mark_read');
    expect(requests, hasLength(3));
    final keys = requests.map((r) => r.headers['Idempotency-Key']).toSet();
    expect(keys, hasLength(1));
    expect(
        keys.single,
        matches(RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test("the caller's Idempotency-Key wins", () async {
    final client = mockClient([
      Reply(body: {'data': <String, Object?>{}})
    ], requests);
    await client.rawRequest('notifications.mark_read',
        options: const RequestOptions(idempotencyKey: 'mine'));
    expect(requests.single.headers['Idempotency-Key'], 'mine');
  });

  test('retries a rate limit, then gives up with a typed exception', () async {
    final client = mockClient([
      Reply(
          status: 429,
          body: error('rate_limited'),
          headers: {'retry-after': '0', 'x-request-id': 'req_1'})
    ], requests);
    await expectLater(
      client.campaigns.list(),
      throwsA(isA<RateLimitedException>()
          .having((e) => e.status, 'status', 429)
          .having((e) => e.retryAfter, 'retryAfter', Duration.zero)
          .having((e) => e.requestId, 'requestId', 'req_1')),
    );
    expect(requests, hasLength(3)); // first attempt + maxRetries
  });

  test(
      'does not retry client errors or unsupported, and maps each code to its class',
      () async {
    final cases = <int, (String, TypeMatcher<ClickAmbassadorException>)>{
      422: ('invalid', isA<InvalidException>()),
      404: ('not_found', isA<NotFoundException>()),
      501: ('unsupported', isA<UnsupportedException>()),
      401: ('unauthorized', isA<UnauthorizedException>()),
      403: ('forbidden', isA<ForbiddenException>()),
      409: ('conflict', isA<ConflictException>()),
    };
    for (final entry in cases.entries) {
      requests = [];
      final client = mockClient(
          [Reply(status: entry.key, body: error(entry.value.$1))], requests);
      await expectLater(
          client.campaigns.list(),
          throwsA(entry.value.$2
              .having((e) => e.details.single.path, 'details', 'name')));
      expect(requests, hasLength(1), reason: 'status ${entry.key}');
    }
  });

  test('an error that is not the API envelope is mapped from the status',
      () async {
    final client = mockClient([Reply(status: 404, body: '<html>')], requests);
    await expectLater(client.me.get(), throwsA(isA<NotFoundException>()));
  });

  test('a response of the wrong shape is a DecodingException', () async {
    final client = mockClient([
      Reply(body: {'data': 3})
    ], requests);
    await expectLater(client.me.get(), throwsA(isA<DecodingException>()));
  });

  test('dryRun adds the query parameter', () async {
    final f = Fixture('campaigns.publish');
    await f.client.campaigns.publish('c1', dryRun: true);
    expect(f.requests.single.url.query, 'dry_run=true');
  });

  test('request() routes path, query and body, and keeps cents an integer',
      () async {
    final client = mockClient([
      Reply(body: {
        'data': {'id': 'c1'}
      })
    ], requests);
    final result = await client.request('campaigns.update',
        params: {'id': 'c 1', 'name': 'New', 'budgetCents': 1500});
    expect(result, {
      'data': {'id': 'c1'}
    });
    expect(
        requests[0].url.toString(), 'https://api.test/api/v1/campaigns/c%201');
    expect(requests[0].body, '{"name":"New","budgetCents":1500}');

    await client
        .request('campaigns.list', params: {'status': 'draft', 'limit': 5});
    expect(requests[1].url.queryParameters, {'status': 'draft', 'limit': '5'});

    expect(() => client.request('campaigns.nope'),
        throwsA(isA<InvalidException>()));
  });

  test('listAll walks offset pages until the total is reached', () async {
    Reply page(List<String> ids, int offset) => Reply(body: {
          'data': [
            for (final id in ids)
              {
                'id': id, 'name': 'n', 'type': 'clipping', 'status': 'active',
                'accessMode': 'public',
                'currency': 'USD', 'budgetCents': 1, 'paidCents': 0,
                'createdAt': '2026-01-02T03:04:05.678Z',
                'spendCents': 0, 'participants': 0, 'views': 0,
                'conversions': 0, //
              }
          ],
          'pagination': {'limit': 2, 'offset': offset, 'total': 3}
        });
    final client = mockClient([
      page(['a', 'b'], 0),
      page(['c'], 2)
    ], requests);
    final ids =
        await client.campaigns.listAll(limit: 2).map((c) => c.id).toList();
    expect(ids, ['a', 'b', 'c']);
    expect(requests.map((r) => r.url.query),
        ['limit=2&offset=0', 'limit=2&offset=2']);
  });

  test('listAll walks numbered pages until hasMore is false', () async {
    Reply page(int n, bool more) => Reply(body: {
          'data': <Object?>[],
          'pagination': {'page': n, 'pageSize': 1, 'hasMore': more}
        });
    final withItem = jsonDecode(
            jsonEncode(Fixture('public.campaigns.list').spec['response']))
        as Map<String, dynamic>;
    final client = mockClient([
      Reply(body: {
        ...withItem,
        'pagination': {'page': 1, 'pageSize': 1, 'hasMore': true}
      }),
      page(2, false)
    ], requests);
    expect(await client.public.campaigns.listAll().length, 1);
    expect(requests.map((r) => r.url.query), ['page=1', 'page=2']);
  });

  test('the operation table matches the vendored document', () {
    expect(operations['campaigns.fund']!.movesMoney, isTrue);
    expect(operations['public.campaigns.list']!.isPublic, isTrue);
    expect(apiVersion, isNotEmpty);
  });
}
