# Changelog

All notable changes to this package are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the package follows [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-12

First release, generated from version 1.0.0 of the Click Ambassador API document.

### Added

- `ClickAmbassador` client with every operation of the API (206: business, creator and the public marketplace reads),
  grouped by resource and typed with generated model classes (`fromJson` / `toJson`).
- `request` and `rawRequest` to call any operation by id.
- Automatic `Idempotency-Key` on mutating calls, retries with backoff on 429, 5xx and network errors, `Retry-After` honoured.
- Typed exceptions (`NotFoundException`, `InvalidException`, ...) with code, status, message, field details and request id.
- `Stream` pagination (`listAll`, `searchAll`) and a `dryRun` argument on the operations that support it.
