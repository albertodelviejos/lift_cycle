// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

/// Opens a URL in a new browser tab (Flutter Web only).
Future<bool> openUrlInNewTab(String url) async {
  html.window.open(url, '_blank');
  return true;
}
