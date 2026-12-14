# Click Ambassador for Dart and Flutter

The official Dart package for the [Click Ambassador](https://clickambassador.com) API. Click Ambassador is a
creator-distribution marketplace: businesses run clipping campaigns (paid per verified view) and ambassador campaigns
(paid per referral outcome); creators join, publish, earn and get paid. Everything a business or a creator can do in the
dashboard is an API operation, and this package has all of them, typed.

- Dart 3, one dependency (`package:http`). Works in Flutter (mobile, desktop, web) and in server or command-line Dart.
- Generated from version **1.0.0** of the API document (`apiVersion`; the snapshot is
  [`openapi/openapi.json`](openapi/openapi.json)).

## Install

The package is not on pub.dev yet. Install it from this repository, pinned to a release tag:

```yaml
# pubspec.yaml
dependencies:
  clickambassador:
    git:
      url: https://github.com/clickambassador/clickambassador-dart.git
      ref: v0.1.2
```

Once published on pub.dev:

```sh
dart pub add clickambassador      # or: flutter pub add clickambassador
```

## Quickstart

Create a token on the Developers page of the dashboard. An organization token (`ca_org_…`) acts as a member inside one
organization; a personal creator token (`ca_cre_…`) acts as one creator. On platforms with environment variables the
client reads `CLICKAMBASSADOR_API_KEY`; in a Flutter app pass `apiKey:` (and keep organization tokens on a server, not
in an app you ship).

### As a business

```dart
import 'package:clickambassador/clickambassador.dart';

final client = ClickAmbassador(); // or ClickAmbassador(apiKey: 'ca_org_…')

final me = await client.me.get();
print('${me.organization?.name} ${me.scopes}');

final draft = await client.campaigns.create(
  const CampaignsCreateParams(name: 'Spring launch clips', type: 'clipping', budgetCents: 50000),
);

// Check that it could be published, without publishing.
final preview = await client.campaigns.publish(draft.id, dryRun: true);

await for (final campaign in client.campaigns.listAll(status: 'active')) {
  print('${campaign.name} ${campaign.spendCents} ${campaign.currency}');
}
client.close();
```

### As a creator

```dart
import 'package:clickambassador/clickambassador.dart';

final client = ClickAmbassador(); // or ClickAmbassador(apiKey: 'ca_cre_…')

final balance = await client.creator.balance.get();
print('Available: ${balance.availableCents} cents');

final open = await client.marketplace.campaigns.search(type: 'clipping', availableOnly: true);
await for (final joined in client.creator.campaigns.listAll()) {
  print('${joined.campaign.name} ${joined.participation.status}');
}
```

### Without a token: the public marketplace

```dart
final client = ClickAmbassador();
final campaigns = await client.public.campaigns.list();
final creator = await client.public.creators.get('somecreator');
```

Runnable versions are in [`example/`](example): `dart run example/public.dart`, `dart run example/business.dart`,
`dart run example/creator.dart`.

## How the surface is shaped

Operation ids map one to one to methods: `campaigns.program.check` is `client.campaigns.program.check(id)`,
`creator.publications.submit` is `client.creator.publications.submit(params)`. Path parameters are positional, the JSON
body is one generated `…Params` object, query parameters are named arguments, and every method takes `options:`.
Each method's documentation names its operation id, scope and flags.

Any operation can also be called by id with one flat map of parameters, which is what the
[operations index](https://clickambassador.com/api/v1/operations) describes:

```dart
final result = await client.request('campaigns.update', params: {'id': '…', 'name': 'New name'});
final csv = (await client.rawRequest('analytics.organization.get',
        params: {'report': 'financial'}, options: const RequestOptions(headers: {'Accept': 'text/csv'})))
    .body;
```

`operations` is the generated table of every operation (method, path, audience, scopes, flags).

Model names are the schema names of the API document. A few (`Notification`, `Thread`) also exist
in Flutter; import with a prefix (`import 'package:clickambassador/clickambassador.dart' as ca;`) or `hide` the one
that collides.

## Authentication

| Setting | Argument | Environment variable | Default |
| --- | --- | --- | --- |
| Token | `apiKey:` | `CLICKAMBASSADOR_API_KEY` | none (public reads only) |
| Base URL | `baseUrl:` | `CLICKAMBASSADOR_BASE_URL` | `https://clickambassador.com` |
| Timeout per attempt | `timeout:` | | 30 seconds |
| Retries | `maxRetries:` | | 2 |
| HTTP client | `httpClient:` | | a new `http.Client` |

The argument wins over the environment (which does not exist on the web). `RequestOptions(apiKey:)` uses another token
for one call (for example a campaign's conversion secret with `conversions.report`). Requests are sent with
`User-Agent: clickambassador-dart/<version>` (browsers do not let a page set that header).

## Errors

Every failure is a `ClickAmbassadorException`; each API error code has its own subclass:

```dart
try {
  await client.campaigns.publish(id);
} on InvalidException catch (e) {
  print(e.details); // path and message for each rejected field
} on ConflictException catch (e) {
  print(e.message); // the state machine refused
} on RateLimitedException catch (e) {
  print(e.retryAfter);
} on ClickAmbassadorException catch (e) {
  print('${e.status} ${e.code} ${e.message} ${e.requestId}');
}
```

| Exception | `code` | Status | Meaning |
| --- | --- | --- | --- |
| `InvalidException` | `invalid` | 422 | Input fails its schema or the domain rejects it; `details` lists the fields |
| `UnauthorizedException` | `unauthorized` | 401 | No token, or one that is unknown, revoked or expired |
| `ForbiddenException` | `forbidden` | 403 | Missing scope, wrong audience, role too low, daily cap reached |
| `NotFoundException` | `not_found` | 404 | No such thing, or it belongs to another organization or creator |
| `ConflictException` | `conflict` | 409 | The state machine refuses, or an Idempotency-Key was reused for another request |
| `RateLimitedException` | `rate_limited` | 429 | More than 600 requests in a minute for this token |
| `UnsupportedException` | `unsupported` | 501 | The platform cannot do it; never answered with invented data |
| `InternalException` | `internal` | 500 | A fault on the API's side |
| `ConnectionException`, `DecodingException` | `connection`, `decoding` | none | Raised locally: no answer arrived, or the answer did not match the expected type |

## Pagination

A list method returns one page (`ListPage<T>` with `data` and `pagination`). Its `…All` twin returns a `Stream` that
fetches page after page as you listen, for all three pagination shapes of the API:

```dart
final first = await client.publications.list(campaignId: id, limit: 50);
print(first.pagination.total);

await for (final publication in client.publications.listAll(campaignId: id)) { … }
```

## Idempotency and retries

Every mutating call carries an `Idempotency-Key`: the one you pass in `RequestOptions(idempotencyKey:)`, otherwise a
fresh UUID. The API replays the first result for 24 hours when the same key arrives again, and answers `conflict` when
the key arrives with a different request.

A call is retried (twice by default, exponential backoff with jitter, `Retry-After` honoured) on 429, on 5xx except
501, and on network errors, and only when repeating is safe: a read, or a call carrying an Idempotency-Key. Retries of
one call reuse its key. Operations that return a secret once (`tokens.create`) are not replayed by the API: a retry
after a lost answer ends in `conflict`.

## Dry run

Operations that support it take `dryRun: true`: the API validates and answers as the real call would (status 200,
`X-Dry-Run: true`) and changes nothing. The argument exists only on those operations; with `request`, pass
`dryRun: true`.

## Money safety

- Amounts are integer cents (`int`) next to a currency. This package never converts them to floating point.
- Operations that move money (`campaigns.fund`, `orders.pay`, `creator.payouts.request`, …;
  `operations[id]!.movesMoney`) need the `money:write` scope in addition to their own, and count against the token's
  optional daily spending cap. Give an agent a token with a cap, and try the call with `dryRun: true` first where the
  operation supports it.
- Pass your own `idempotencyKey` for a payment you may repeat from your side (for example after a crash), so the
  second attempt cannot pay twice.

## Versioning

The package follows semantic versioning; `sdkVersion` is its version and `apiVersion` the API document version it was
generated from. The API adds and does not rename, so enumerated values are typed as `String` (the allowed values are in
each property's documentation) and unknown response fields are ignored: a newer API does not break an older package.

## Development

```sh
dart pub get
python3 scripts/generate.py   # regenerate lib/src/generated and the test fixtures from openapi/openapi.json
dart format . && dart analyze --fatal-infos
dart test                     # the offline tests call every operation against a fixture derived from the API document
```

Hand-written code (transport, retries, errors, pagination) is in `lib/src/*.dart`; everything under
`lib/src/generated/` is rewritten by the generator. The `Sync spec` workflow fetches the live API document every day
and opens a pull request when it changed.

### Releasing

Set the version in `pubspec.yaml` and `lib/src/version.dart`, add a CHANGELOG entry, then push a `v<version>` tag. The
`Release` workflow builds the archive, attests its build provenance and attaches it to a GitHub Release. Verify a
downloaded archive with:

```sh
gh attestation verify clickambassador-dart-0.1.2.tar.gz --repo clickambassador/clickambassador-dart
```

Publishing to pub.dev is off until the owner sets it up, once:

1. Sign in to pub.dev with the Google account that should own the package (ideally create a
   [verified publisher](https://dart.dev/tools/pub/verified-publishers) for `clickambassador.com`).
2. Publish the first version by hand from a checkout of the tag: `dart pub publish`. pub.dev only allows automated
   publishing for a package that already exists.
3. On pub.dev open the package's Admin tab, enable "Automated publishing" from GitHub Actions, repository
   `clickambassador/clickambassador-dart`, tag pattern `v{{version}}`.
4. In this repository add the Actions variable `PUB_DEV_PUBLISH` with the value `true`
   (Settings > Secrets and variables > Actions > Variables). No secret is needed: the workflow authenticates to pub.dev
   with GitHub's OIDC token.

From then on every `v*` tag is published by the workflow.

## Links

- Developer guide: https://clickambassador.com/developers
- API reference: https://clickambassador.com/developers/api
- OpenAPI document: https://clickambassador.com/api/v1/openapi.json
- For agents: https://clickambassador.com/llms.txt and the MCP server at `https://clickambassador.com/api/mcp`
- Security: [SECURITY.md](SECURITY.md) · License: [MIT](LICENSE)
