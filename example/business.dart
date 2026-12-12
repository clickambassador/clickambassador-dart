// Acting as a business: an organization token (ca_org_…) in CLICKAMBASSADOR_API_KEY.
//   CLICKAMBASSADOR_API_KEY=ca_org_... dart run example/business.dart
// Creates a draft campaign and checks, as a dry run, whether it could be published. Moves no money.
import 'package:clickambassador/clickambassador.dart';

Future<void> main() async {
  final client = ClickAmbassador();
  try {
    final me = await client.me.get();
    print(
        'Token acts in ${me.organization?.name} as ${me.organization?.role}; scopes: ${me.scopes}');

    await for (final campaign in client.campaigns.listAll(status: 'active')) {
      // Money is integer cents next to a currency.
      print(
          '- ${campaign.name}: spent ${campaign.spendCents} of ${campaign.budgetCents} ${campaign.currency} cents');
    }

    final draft = await client.campaigns.create(
      const CampaignsCreateParams(
          name: 'Spring launch clips', type: 'clipping', budgetCents: 50000),
    );
    print('Created draft ${draft.id}');

    // dryRun: validates and answers as the real call would, changing nothing.
    final preview = await client.campaigns.publish(draft.id, dryRun: true);
    print('A real publish would leave it ${preview.status}');
  } on ClickAmbassadorException catch (e) {
    // code, status, message, field details and the request id when the API sent one.
    print('Failed: $e');
  } finally {
    client.close();
  }
}
