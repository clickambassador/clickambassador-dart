// Acting as a creator: a personal token (ca_cre_…) in CLICKAMBASSADOR_API_KEY.
//   CLICKAMBASSADOR_API_KEY=ca_cre_... dart run example/creator.dart
// Reads only: who the token is, the balance, joined campaigns and a marketplace search.
import 'package:clickambassador/clickambassador.dart';

Future<void> main() async {
  final client = ClickAmbassador();
  try {
    final me = await client.me.get();
    print('Token acts as @${me.creator?.username}');

    final balance = await client.creator.balance.get();
    print(
        'Available: ${balance.availableCents} cents (payout minimum ${balance.minPayoutCents} cents)');

    await for (final joined in client.creator.campaigns.listAll()) {
      print(
          '- ${joined.group}: ${joined.campaign.name} (${joined.participation.status})');
    }

    final found = await client.marketplace.campaigns
        .search(type: 'clipping', availableOnly: true, limit: 5);
    for (final campaign in found.data) {
      print('- open: ${campaign.name} by ${campaign.orgName}');
    }
  } on ClickAmbassadorException catch (e) {
    print('Failed: $e');
  } finally {
    client.close();
  }
}
