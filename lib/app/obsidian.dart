import 'adaptive_card_layout.dart';

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';
import 'appearance_preferences.dart';

export 'appearance_preferences.dart';

const progressThickness = 4.0;
const odinEditorShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(4)),
);
const odinEditorInsets = EdgeInsets.symmetric(horizontal: 20, vertical: 16);

ThemeData obsidian(
  Color primary,
  bool comfortable, {
  OdinPalette palette = OdinPalette.dark,
}) {
  final base = palette.isLight
      ? const ColorScheme.light()
      : const ColorScheme.dark();
  final scheme = base.copyWith(
    primary: primary,
    onPrimary: accentForeground(primary),
    surface: palette.surface,
    surfaceContainerLow: palette.surface,
    surfaceContainer: palette.raised,
    surfaceContainerHigh: palette.raised,
    surfaceContainerHighest: palette.progressTrack,
    onSurface: palette.text,
    onSurfaceVariant: palette.secondary,
    outline: palette.border,
    outlineVariant: palette.border,
    secondary: primary,
    onSecondary: accentForeground(primary),
    secondaryContainer: Color.alphaBlend(
      primary.withValues(alpha: .14),
      palette.surface,
    ),
    onSecondaryContainer: palette.text,
    error: palette.error,
  );
  final safeInk = contrast(primary, palette.surface) >= 4.5
      ? primary
      : palette.text;
  final bars = palette.isLight ? Brightness.dark : Brightness.light;
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    visualDensity: comfortable ? VisualDensity.standard : VisualDensity.compact,
    dividerColor: palette.border,
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: palette.text,
        borderRadius: BorderRadius.circular(4),
      ),
      textStyle: TextStyle(color: palette.surface),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        return states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.outline;
      }),
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: progressThickness,
      trackShape: OdinSliderTrackShape(),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearMinHeight: progressThickness,
      linearTrackColor: palette.progressTrack,
    ),
    focusColor: safeInk.withValues(alpha: .25),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: bars,
        statusBarBrightness: scheme.brightness,
        systemNavigationBarColor: palette.background,
        systemNavigationBarIconBrightness: bars,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: palette.text,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: safeInk),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: safeInk),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: const OutlineInputBorder(),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: safeInk, width: 2),
      ),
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

  static String tinted(String svg, Color color, OdinPalette palette) => svg
      .replaceAll(
        '#101316',
        colorHex(palette.isLight ? palette.surface : const Color(0xff101316)),
      )
      .replaceAll(
        '#25292d',
        colorHex(palette.isLight ? palette.border : const Color(0xff25292d)),
      )
      .replaceAll('#3fb950', colorHex(color));

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: FutureBuilder<String>(
      future: _asset,
      builder: (context, snapshot) => snapshot.hasData
          ? SvgPicture.string(
              tinted(snapshot.data!, color, context.odin),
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
    this.borderColor,
    super.key,
  });
  final String title;
  final String? detail;
  final Color? borderColor;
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
        : Text(
            detail!,
            style: TextStyle(color: context.odin.secondary, fontSize: 12),
          );
    final heading = inlineDetail && count != null
        ? Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [titleText, count],
          )
        : titleText;
    final slot = LayoutCardControls.of(context);
    final action = slot?.editing == true ? slot?.controls : titleAction;
    final compactHeader = slot?.compactHeader ?? false;
    final reserved = slot?.actionWidth != null && !compactHeader;
    final actionWidth = slot?.actionWidth ?? 0;
    final content = LayoutCardControls(
      editing: false,
      controls: null,
      child: Material(type: MaterialType.transparency, child: child),
    );
    final header = Padding(
      padding: EdgeInsets.only(bottom: headerGap),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: reserved
              ? minimumHeaderHeight.clamp(48, double.infinity)
              : minimumHeaderHeight,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (compactHeader)
                heading
              else if (reserved)
                Row(
                  children: [
                    Expanded(child: heading),
                    if (actionWidth > 0)
                      SizedBox(
                        width: actionWidth,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: action,
                        ),
                      ),
                  ],
                )
              else if (action == null)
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
    final panel = Container(
      width: double.infinity,
      padding: compactHeader
          ? const EdgeInsets.fromLTRB(inset, 34, inset, inset)
          : const EdgeInsets.all(inset),
      decoration: BoxDecoration(
        color: context.odin.surface,
        border: Border.all(
          color: borderColor ?? context.odin.border,
          width: outline,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: buildPreview != null
          ? LayoutCardControls(
              editing: false,
              controls: null,
              child: Material(
                type: MaterialType.transparency,
                child: buildPreview!(header),
              ),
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
    if (!compactHeader) return panel;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        panel,
        if (action != null)
          Positioned(
            top: 0,
            right: 2,
            child: SizedBox(height: 34, child: action),
          ),
      ],
    );
  }
}
