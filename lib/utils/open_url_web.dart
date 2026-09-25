import 'package:web/web.dart' as web;

/// Opens a URL in a new browser tab (Flutter Web only).
Future<bool> openUrlInNewTab(String url) async {
  web.window.open(url, '_blank');
  return true;
}
