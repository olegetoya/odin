import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';

const background = Color(0xff090b0d),
    surface = Color(0xff111417),
    raised = Color(0xff161b22),
    border = Color(0xff252b30),
    secondary = Color(0xff8b949e),
    progressTrack = Color(0xff3d464f);
const progressThickness = 4.0;
const successColor = Color(0xff3fb950);
const accents = {
  'Emerald': 0xff3fb950,
  'Sapphire': 0xff599df5,
  'Amethyst': 0xffb392f0,
  'Crimson': 0xffed646e,
  'Amber': 0xffe6ad49,
  'Arctic': 0xff68ced9,
  'Rose': 0xffef99bd,
  'Silver': 0xffb9c1ca,
};
Color readableAccent(Color c) {
  while ((c.computeLuminance() + .05) / (raised.computeLuminance() + .05) <
      4.5) {
    c = Color.lerp(c, Colors.white, .12)!;
  }
  return c;
}

ThemeData obsidian(Color accent, bool comfortable) {
  final primary = readableAccent(accent);
  final scheme = ColorScheme.dark(
    primary: primary,
    onPrimary: Colors.black,
    surface: surface,
    onSurface: const Color(0xffe6edf3),
    outline: border,
    secondary: primary,
    error: const Color(0xffff8585),
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    visualDensity: comfortable ? VisualDensity.standard : VisualDensity.compact,
    dividerColor: border,
    sliderTheme: const SliderThemeData(
      trackHeight: progressThickness,
      trackShape: OdinSliderTrackShape(),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      linearMinHeight: progressThickness,
      linearTrackColor: progressTrack,
    ),
    focusColor: primary.withValues(alpha: .25),
    appBarTheme: const AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
  );
}

class OdinSliderTrackShape extends RoundedRectSliderTrackShape {
  const OdinSliderTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) => super.paint(
    context,
    offset,
    parentBox: parentBox,
    sliderTheme: sliderTheme,
    enableAnimation: enableAnimation,
    textDirection: textDirection,
    thumbCenter: thumbCenter,
    secondaryOffset: secondaryOffset,
    isDiscrete: isDiscrete,
    isEnabled: isEnabled,
    additionalActiveTrackHeight: 0,
  );
}

class OrbitLogo extends StatelessWidget {
  const OrbitLogo(this.color, {this.size = 38, super.key});
  final Color color;
  final double size;
  static final Future<String> _asset = rootBundle.loadString(
    'assets/odin-logo.svg',
  );
  static Future<String> get loaded => _asset;

  static String tinted(String svg, Color color) => svg.replaceAll(
    '#3fb950',
    '#${color.toARGB32().toRadixString(16).substring(2)}',
  );

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: FutureBuilder<String>(
      future: _asset,
      builder: (context, snapshot) => snapshot.hasData
          ? SvgPicture.string(
              tinted(snapshot.data!, color),
              semanticsLabel: 'ODIN orbit',
            )
          : const SizedBox.shrink(),
    ),
  );
}

class Panel extends StatelessWidget {
  static const inset = 18.0;
  static const outline = 1.0;
  const Panel(
    this.title,
    this.child, {
    this.detail,
    this.footer,
    this.inlineDetail = false,
    this.titleAction,
    this.expandContent = false,
    this.headerGap = 14,
    this.trailingTitleAction = false,
    this.titleStyle,
    this.minimumHeaderHeight = 0,
    this.buildPreview,
    this.borderColor = border,
    super.key,
  });
  final String title;
  final String? detail;
  final Color borderColor;
  final Widget child;
  final Widget? titleAction, footer;
  final bool inlineDetail;
  final bool expandContent, trailingTitleAction;
  final TextStyle? titleStyle;
  final double headerGap, minimumHeaderHeight;
  final Widget Function(Widget header)? buildPreview;

  @override
  Widget build(BuildContext context) {
    final titleText = Text(
      title,
      style:
          titleStyle ??
          const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
    );
    final count = detail == null
        ? null
        : Text(detail!, style: const TextStyle(color: secondary, fontSize: 12));
    final heading = inlineDetail && count != null
        ? Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [titleText, count],
          )
        : titleText;
    final action = titleAction;
    final content = Material(type: MaterialType.transparency, child: child);
    final header = Padding(
      padding: EdgeInsets.only(bottom: headerGap),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minimumHeaderHeight),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (action == null)
                heading
              else
                Row(
                  mainAxisSize: trailingTitleAction
                      ? MainAxisSize.max
                      : MainAxisSize.min,
                  children: [
                    if (trailingTitleAction)
                      Expanded(child: heading)
                    else
                      Flexible(child: heading),
                    action,
                  ],
                ),
              if (!inlineDetail) ?count,
            ],
          ),
        ),
      ),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        if (expandContent) Expanded(child: content) else content,
      ],
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(inset),
      decoration: BoxDecoration(
        color: surface,
        border: Border.all(color: borderColor, width: outline),
        borderRadius: BorderRadius.circular(4),
      ),
      child: buildPreview != null
          ? Material(
              type: MaterialType.transparency,
              child: buildPreview!(header),
            )
          : footer == null
          ? body
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                body,
                if (OdinLayout.windows)
                  Align(alignment: Alignment.center, child: footer)
                else
                  footer!,
              ],
            ),
    );
  }
}
