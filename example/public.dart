// The public marketplace reads need no token.
//   dart run example/public.dart
import 'package:clickambassador/clickambassador.dart';

Future<void> main() async {
  final client = ClickAmbassador();
  try {
    final page = await client.public.campaigns.list();
    print('Open campaigns on the first page: ${page.data.length}');
    for (final campaign in page.data.take(5)) {
      print(
          '- ${campaign.name} by ${campaign.orgName} [${campaign.type}] on ${campaign.platforms.join(', ')}');
    }

    final industries = await client.public.industries.list();
    print('Industries: ${industries.take(8).join(', ')}');

    final all = await client.operations.list();
    print(
        'The API has ${all.length} operations; this package was generated from version $apiVersion.');
  } finally {
    client.close();
  }
}
