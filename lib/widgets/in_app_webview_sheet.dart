import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:lift_cycle/theme.dart';
import 'package:lift_cycle/utils/open_url.dart';

/// A lightweight in-app browser presented as a bottom sheet.
///
/// Use for opening external links (e.g., exercise video URLs) without leaving
/// the current workflow.
class InAppWebViewSheet extends StatefulWidget {
  final String url;
  final String title;

  const InAppWebViewSheet({super.key, required this.url, required this.title});

  static Future<void> show(BuildContext context, {required String url, required String title}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => InAppWebViewSheet(url: url, title: title),
    );
  }

  @override
  State<InAppWebViewSheet> createState() => _InAppWebViewSheetState();
}

class _InAppWebViewSheetState extends State<InAppWebViewSheet> {
  WebViewController? _controller;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  Uri? _normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // Accept already-valid absolute URLs.
    final direct = Uri.tryParse(trimmed);
    if (direct != null && direct.hasScheme && direct.host.isNotEmpty) return direct;

    // Common case: users paste without scheme.
    final withScheme = Uri.tryParse('https://$trimmed');
    if (withScheme != null && withScheme.hasScheme && withScheme.host.isNotEmpty) return withScheme;
    return null;
  }

  void _initController() {
    final uri = _normalizeUrl(widget.url);
    if (uri == null) {
      setState(() {
        _error = 'Invalid URL';
        _isLoading = false;
      });
      return;
    }

    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (_) {
              if (mounted) setState(() => _isLoading = true);
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _isLoading = false);
            },
            onWebResourceError: (err) {
              debugPrint('InAppWebViewSheet: web resource error: ${err.description}');
              if (!mounted) return;
              setState(() {
                _error = err.description;
                _isLoading = false;
              });
            },
          ),
        )
        ..loadRequest(uri);

      setState(() {
        _controller = controller;
        _error = null;
      });
    } catch (e, st) {
      debugPrint('InAppWebViewSheet: failed to init webview: $e');
      debugPrint('$st');
      setState(() {
        _controller = null;
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height;

    return SizedBox(
      height: height * 0.92,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(widget.title, style: context.textStyles.titleMedium?.semiBold, overflow: TextOverflow.ellipsis),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => context.pop(),
                  icon: Icon(Icons.close, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
                  border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Stack(
                  children: [
                    if (kIsWeb)
                      Center(
                        child: Padding(
                          padding: AppSpacing.paddingMd,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.open_in_new, color: theme.colorScheme.onSurfaceVariant),
                              const SizedBox(height: AppSpacing.sm),
                              Text('Open video link', style: context.textStyles.titleSmall?.semiBold),
                              const SizedBox(height: AppSpacing.xs),
                              SelectableText(widget.url, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
                              const SizedBox(height: AppSpacing.md),
                              FilledButton.icon(
                                onPressed: () => openUrlInNewTab(widget.url),
                                icon: Icon(Icons.open_in_new, color: theme.colorScheme.onPrimary),
                                label: Text('Open in new tab', style: TextStyle(color: theme.colorScheme.onPrimary)),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                    if (_error != null)
                      Center(
                        child: Padding(
                          padding: AppSpacing.paddingMd,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.link_off, color: theme.colorScheme.error),
                              const SizedBox(height: AppSpacing.sm),
                              Text('Could not open link', style: context.textStyles.titleSmall?.semiBold),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                _error!,
                                style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              FilledButton(
                                onPressed: _initController,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (_controller != null)
                      WebViewWidget(controller: _controller!),
                    if (_isLoading)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Container(
                            color: theme.colorScheme.surface.withValues(alpha: 0.55),
                            child: const Center(child: CircularProgressIndicator()),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ),
    );
  }
}
