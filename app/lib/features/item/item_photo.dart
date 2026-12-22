import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// A photo from the app's folder, or a plain placeholder if it cannot be
/// read.
class ItemPhoto extends StatelessWidget {
  const ItemPhoto({
    super.key,
    required this.file,
    required this.fit,
    required this.semanticLabel,
    this.cacheWidth,
  });

  final File file;
  final BoxFit fit;

  /// Read by screen readers; null hides the photo from them.
  final String? semanticLabel;

  /// Decoded width in pixels, to save memory with large photos.
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    final image = Image.file(
      file,
      fit: fit,
      cacheWidth: cacheWidth,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stackTrace) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Center(
          child: Icon(
            Icons.image_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    // On the wrapper, so the description is read even for the placeholder.
    final label = semanticLabel;
    if (label == null) return ExcludeSemantics(child: image);
    return Semantics(container: true, label: label, image: true, child: image);
  }
}
