import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:lift_cycle/theme.dart';
import 'package:lift_cycle/utils/open_url.dart';

/// Inline YouTube embed that can be placed directly inside a screen.
///
/// - Mobile/Desktop (non-web): uses `webview_flutter` to render the iframe embed.
/// - Web: falls back to an "Open in new tab" CTA (Dreamflow does not support
///   webview_flutter on web).
class YoutubeInlinePlayer extends StatefulWidget {
  final String url;
  final String title;
  final bool showOpenButton;

  const YoutubeInlinePlayer({super.key, required this.url, required this.title, this.showOpenButton = true});

  /// Returns a normalized YouTube video id if the URL is a YouTube link.
  static String? extractVideoId(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return null;

    final host = uri.host.replaceFirst('www.', '');

    if (host == 'youtu.be') {
      final seg = uri.pathSegments;
      if (seg.isEmpty) return null;
      final id = seg.first.trim();
      return id.isEmpty ? null : id;
    }

    if (host.endsWith('youtube.com')) {
      // Typical: https://www.youtube.com/watch?v=VIDEO_ID
      final v = uri.queryParameters['v'];
      if (v != null && v.trim().isNotEmpty) return v.trim();

      // Shorts: /shorts/VIDEO_ID
      final seg = uri.pathSegments;
      final shortsIndex = seg.indexOf('shorts');
      if (shortsIndex != -1 && seg.length > shortsIndex + 1) {
        final id = seg[shortsIndex + 1].trim();
        return id.isEmpty ? null : id;
      }

      // Embed: /embed/VIDEO_ID
      final embedIndex = seg.indexOf('embed');
      if (embedIndex != -1 && seg.length > embedIndex + 1) {
        final id = seg[embedIndex + 1].trim();
        return id.isEmpty ? null : id;
      }
    }

    return null;
  }

  static Uri? toEmbedUri(String rawUrl) {
    final id = extractVideoId(rawUrl);
    if (id == null) return null;
    // `playsinline=1` makes iOS Safari behave closer to inline playback.
    return Uri.parse('https://www.youtube.com/embed/$id?playsinline=1&rel=0&modestbranding=1');
  }

  @override
  State<YoutubeInlinePlayer> createState() => _YoutubeInlinePlayerState();
}

class _YoutubeInlinePlayerState extends State<YoutubeInlinePlayer> {
  WebViewController? _controller;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  void _init() {
    final embedUri = YoutubeInlinePlayer.toEmbedUri(widget.url);
    if (embedUri == null) {
      setState(() {
        _controller = null;
        _error = 'Invalid YouTube URL';
        _isLoading = false;
      });
      return;
    }

    try {
      // Use an iframe inside HTML so it stays responsive.
      final html = '''
<!doctype html>
<html>
  <head>
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <style>
      html, body { margin: 0; padding: 0; background: transparent; height: 100%; }
      .wrap { position: relative; width: 100%; height: 100%; }
      iframe { position: absolute; top: 0; left: 0; width: 100%; height: 100%; border: 0; }
    </style>
  </head>
  <body>
    <div class="wrap">
      <iframe
        src="$embedUri"
        allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
        allowfullscreen
      ></iframe>
    </div>
  </body>
</html>
''';

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0x00000000))
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (_) {
              if (mounted) setState(() => _isLoading = true);
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _isLoading = false);
            },
            onWebResourceError: (err) {
              debugPrint('YoutubeInlinePlayer: web resource error: ${err.description}');
              if (!mounted) return;
              setState(() {
                _error = err.description;
                _isLoading = false;
              });
            },
          ),
        )
        ..loadHtmlString(html);

      setState(() {
        _controller = controller;
        _error = null;
      });
    } catch (e, st) {
      debugPrint('YoutubeInlinePlayer: failed to init: $e');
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
    final embedUri = YoutubeInlinePlayer.toEmbedUri(widget.url);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
              border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55)),
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                children: [
                  if (kIsWeb)
                    Center(
                      child: Padding(
                        padding: AppSpacing.paddingMd,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_circle_outline, color: theme.colorScheme.onSurfaceVariant, size: 28),
                            const SizedBox(height: AppSpacing.sm),
                            Text('Open YouTube video', style: context.textStyles.titleSmall?.semiBold),
                            const SizedBox(height: AppSpacing.xs),
                            SelectableText(widget.url, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
                            if (widget.showOpenButton) ...[
                              const SizedBox(height: AppSpacing.md),
                              FilledButton.icon(
                                onPressed: () => openUrlInNewTab(widget.url),
                                icon: Icon(Icons.open_in_new, color: theme.colorScheme.onPrimary),
                                label: Text('Open in new tab', style: TextStyle(color: theme.colorScheme.onPrimary)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else if (_error != null)
                    Center(
                      child: Padding(
                        padding: AppSpacing.paddingMd,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.link_off, color: theme.colorScheme.error),
                            const SizedBox(height: AppSpacing.sm),
                            Text('Could not load video', style: context.textStyles.titleSmall?.semiBold),
                            const SizedBox(height: AppSpacing.xs),
                            Text(_error!, style: context.textStyles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
                            if (widget.showOpenButton) ...[
                              const SizedBox(height: AppSpacing.md),
                              FilledButton.icon(
                                onPressed: () => openUrlInNewTab(widget.url),
                                icon: Icon(Icons.open_in_new, color: theme.colorScheme.onPrimary),
                                label: Text('Open in browser', style: TextStyle(color: theme.colorScheme.onPrimary)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else if (_controller != null)
                    WebViewWidget(controller: _controller!),
                  if (!kIsWeb && _isLoading)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Container(
                          color: theme.colorScheme.surface.withValues(alpha: 0.45),
                          child: const Center(child: CircularProgressIndicator()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (widget.showOpenButton && embedUri != null && !kIsWeb) ...[
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Icon(Icons.ondemand_video, size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'YouTube',
                  style: context.textStyles.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              TextButton.icon(
                onPressed: () => openUrlInNewTab(widget.url),
                icon: Icon(Icons.open_in_new, color: theme.colorScheme.primary),
                label: Text('Open', style: TextStyle(color: theme.colorScheme.primary)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
