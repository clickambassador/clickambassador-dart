import 'package:clickambassador/clickambassador.dart';
import 'package:test/test.dart';

import '../example/public.dart' as public_example;

/// Runs example/public.dart against the live API. These endpoints need no credentials and change
/// nothing. Skipped when the network is unreachable.
void main() {
  test('the public example runs against the live API', () async {
    final client = ClickAmbassador(apiKey: '', maxRetries: 0);
    try {
      await client.public.industries.list();
    } on ConnectionException catch (e) {
      markTestSkipped('offline: ${e.message}');
      return;
    } finally {
      client.close();
    }
    await public_example.main();
  });

  test('an invalid token answers the typed unauthorized error', () async {
    final client = ClickAmbassador(apiKey: 'ca_org_invalid', maxRetries: 0);
    try {
      await client.me.get();
      fail('expected unauthorized');
    } on ConnectionException catch (e) {
      markTestSkipped('offline: ${e.message}');
    } on UnauthorizedException catch (e) {
      expect(e.status, 401);
    } finally {
      client.close();
    }
  });
}
