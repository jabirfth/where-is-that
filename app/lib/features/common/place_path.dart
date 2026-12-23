import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

/// The path of a place, such as "Garage › Shelf 2 › Box 3", or "No place".
///
/// On one line (the default), names are dropped from the start until the
/// path fits, so the innermost place stays visible: "… › Shelf 2 › Box 3".
/// With [wrap], the whole path is shown on as many lines as needed.
/// Screen readers hear the names in order, without the separator symbol.
class PlacePath extends StatelessWidget {
  const PlacePath(this.path, {super.key, this.wrap = false, this.style});

  final List<String> path;
  final bool wrap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (path.isEmpty) {
      return Text(
        l10n.noPlace,
        style: style,
        maxLines: wrap ? null : 1,
        overflow: wrap ? null : TextOverflow.ellipsis,
      );
    }
    final full = path.join(l10n.pathSeparator);
    final spoken = path.join(l10n.pathSpokenSeparator);

    final Widget text;
    if (wrap) {
      text = Text(full, style: style);
    } else {
      text = LayoutBuilder(
        builder: (context, constraints) => Text(
          _fitting(context, constraints.maxWidth, l10n),
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    return Semantics(label: spoken, excludeSemantics: true, child: text);
  }

  /// The longest end of the path that fits in [maxWidth].
  String _fitting(
    BuildContext context,
    double maxWidth,
    AppLocalizations l10n,
  ) {
    final full = path.join(l10n.pathSeparator);
    if (!maxWidth.isFinite) return full;
    final textStyle = DefaultTextStyle.of(context).style.merge(style);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    bool fits(String text) {
      painter
        ..text = TextSpan(text: text, style: textStyle)
        ..layout();
      return painter.width <= maxWidth;
    }

    try {
      if (fits(full)) return full;
      for (var start = 1; start < path.length; start++) {
        final shortened = [
          l10n.pathEllipsis,
          ...path.skip(start),
        ].join(l10n.pathSeparator);
        if (fits(shortened) || start == path.length - 1) return shortened;
      }
      return full;
    } finally {
      painter.dispose();
    }
  }
}
