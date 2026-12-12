# Security

Report a vulnerability in this package or in the Click Ambassador API to **security@clickambassador.com**.
Please do not open a public issue for it. Include what you found, how to reproduce it and the version affected;
we answer within three working days.

Never put an API token in an issue, a pull request or a log. If a token was exposed, revoke it at once in the
dashboard (Developers page) or with the `tokens.revoke` operation, then create a new one.

Releases carry a build-provenance attestation. Verify a downloaded artifact with:

```sh
gh attestation verify <file> --repo clickambassador/clickambassador-dart
```
