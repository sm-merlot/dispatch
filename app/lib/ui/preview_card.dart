import 'package:flutter/material.dart';

import '../chat/previews.dart';
import 'chat_screen.dart' show copyText, openLink;
import '../words/tr.dart';

/// What the page behind a link says of itself.
class PreviewCard extends StatelessWidget {
  const PreviewCard(this.preview, {super.key, required this.color, required this.onRemove, this.small = false});
  final LinkPreview preview;

  /// Of the text around it.
  final Color color;

  final VoidCallback onRemove;

  /// Before it is sent: the picture at the side.
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final picture = preview.picture;
    final words = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          Text(preview.title, maxLines: small ? 1 : 2, overflow: TextOverflow.ellipsis,
              style: theme.bodyMedium?.copyWith(color: color, fontWeight: FontWeight.w600)),
          if (preview.words.isNotEmpty)
            Text(preview.words, maxLines: small ? 1 : 3, overflow: TextOverflow.ellipsis,
                style: theme.bodySmall?.copyWith(color: color.withValues(alpha: 0.85))),
          Text(preview.site, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.labelSmall?.copyWith(color: color.withValues(alpha: 0.7))),
        ],
      ),
    );
    final remove = IconButton(
      onPressed: onRemove,
      tooltip: tr('Remove the preview'),
      icon: Icon(Icons.close, size: 18, color: color.withValues(alpha: 0.7)),
    );
    Widget image({double? width, double? height}) => Image.memory(picture!, width: width, height: height, fit: BoxFit.cover,
        gaplessPlayback: true, excludeFromSemantics: true, errorBuilder: (_, _, _) => const SizedBox());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: small ? null : () => openLink(preview.url),
          onLongPress: small ? null : () => copyText(context, preview.url),
          onSecondaryTap: small ? null : () => copyText(context, preview.url),
          child: small
              ? Row(children: [if (picture != null) image(width: 64, height: 64), Expanded(child: words), remove])
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (picture != null) ConstrainedBox(constraints: const BoxConstraints(maxHeight: 200), child: image()),
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: words), remove]),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
