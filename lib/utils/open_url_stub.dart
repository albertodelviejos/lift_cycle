import 'package:flutter/foundation.dart';

/// Opens a URL in a new browser tab when running on Flutter Web.
///
/// On mobile/desktop, this is a no-op (we open links in-app via WebView).
Future<bool> openUrlInNewTab(String url) async {
  debugPrint('openUrlInNewTab: not supported on this platform. url=$url');
  return false;
}
