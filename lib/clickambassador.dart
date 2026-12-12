/// Official Dart and Flutter client for the Click Ambassador API.
///
/// ```dart
/// import 'package:clickambassador/clickambassador.dart';
///
/// final client = ClickAmbassador(apiKey: 'ca_org_…');
/// final me = await client.me.get();
/// ```
library;

export 'src/client.dart';
export 'src/errors.dart';
export 'src/generated/models.dart';
export 'src/generated/operations.dart';
export 'src/generated/resources.dart';
export 'src/operation_info.dart';
export 'src/pagination.dart';
export 'src/version.dart';
