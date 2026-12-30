import 'package:url_launcher/url_launcher.dart';

import 'logger.dart';

/// Открыть ссылку во внешнем приложении: магазин, банк, страница оплаты.
/// На вебе — в новой вкладке. false — открыть было нечем.
Future<bool> openExternal(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
  } catch (e) {
    Log.w('links', 'не открылась ссылка: $e');
    return false;
  }
}
