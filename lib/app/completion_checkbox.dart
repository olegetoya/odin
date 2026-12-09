import 'package:material_ui/material_ui.dart';

const completionStylePreference = 'completion_checkbox_style';

enum CompletionStyle {
  classic('Classic'),
  round('Round'),
  outline('Outline'),
  minimal('Minimal');

  const CompletionStyle(this.label);
  final String label;

  static CompletionStyle fromPreference(int? value) =>
      value != null && value >= 0 && value < values.length
      ? values[value]
      : classic;
}

class CompletionStyleScope extends InheritedWidget {
  const CompletionStyleScope(this.style, {required super.child, super.key});

  final CompletionStyle style;

  static CompletionStyle of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CompletionStyleScope>()
          ?.style ??
      CompletionStyle.classic;

  @override
  bool updateShouldNotify(CompletionStyleScope oldWidget) =>
      style != oldWidget.style;
}

class CompletionCheckboxTheme extends StatelessWidget {
  const CompletionCheckboxTheme({required this.child, this.preview, super.key});

  final Widget child;
  final CompletionStyle? preview;

  @override
  Widget build(BuildContext context) {
    final style = preview ?? CompletionStyleScope.of(context);
    if (style == CompletionStyle.classic) return child;
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    final outlined = style == CompletionStyle.outline;
    final minimal = style == CompletionStyle.minimal;
    return CheckboxTheme(
      data: CheckboxTheme.of(context).copyWith(
        shape: style == CompletionStyle.round
            ? const CircleBorder()
            : RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
        side: WidgetStateBorderSide.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          final disabled = states.contains(WidgetState.disabled);
          if (selected && minimal) return BorderSide.none;
          final color = disabled
              ? scheme.onSurface.withValues(alpha: .38)
              : selected
              ? accent
              : scheme.onSurfaceVariant;
          return BorderSide(color: color, width: 2);
        }),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (outlined || minimal || !states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return states.contains(WidgetState.disabled)
              ? scheme.onSurface.withValues(alpha: .38)
              : accent;
        }),
        checkColor: WidgetStateProperty.resolveWith(
          (states) => outlined || minimal
              ? (states.contains(WidgetState.disabled)
                    ? scheme.onSurface.withValues(alpha: .38)
                    : accent)
              : scheme.onPrimary,
        ),
      ),
      child: child,
    );
  }
}

class CompletionCheckbox extends StatelessWidget {
  const CompletionCheckbox({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    this.preview,
    super.key,
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;
  final String? semanticLabel;
  final CompletionStyle? preview;

  @override
  Widget build(BuildContext context) => CompletionCheckboxTheme(
    preview: preview,
    child: Checkbox(
      value: value,
      onChanged: onChanged,
      semanticLabel: semanticLabel,
    ),
  );
}
