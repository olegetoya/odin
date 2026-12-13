import 'dart:ui' show DisplayFeature;

import 'package:flutter/widgets.dart';

import 'layout.dart';

const interfaceScalePreference = 'interface_scale';
const systemInterfaceScale = 0;
const interfaceScaleStep = 5;

int get minimumInterfaceScale => 75;
int get maximumInterfaceScale => 150;

int readInterfaceScale(int? value) =>
    OdinLayout.windows &&
        value != null &&
        value >= minimumInterfaceScale &&
        value <= maximumInterfaceScale &&
        value % interfaceScaleStep == 0
    ? value
    : systemInterfaceScale;

class InterfaceScale extends StatelessWidget {
  const InterfaceScale({
    required this.percentage,
    required this.data,
    required this.child,
    super.key,
  });

  final int percentage;
  final MediaQueryData data;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final factor = percentage == systemInterfaceScale ? 1.0 : percentage / 100;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Lay out the navigator and its overlays in scaled logical units.
        // FittedBox maps those units back to the view for paint and hit tests.
        final viewport = constraints.biggest / factor;
        return FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: viewport,
            child: MediaQuery(
              data: factor == 1
                  ? data
                  : data.copyWith(
                      size: viewport,
                      devicePixelRatio: data.devicePixelRatio * factor,
                      padding: data.padding / factor,
                      viewPadding: data.viewPadding / factor,
                      viewInsets: data.viewInsets / factor,
                      systemGestureInsets: data.systemGestureInsets / factor,
                      displayFeatures: [
                        for (final feature in data.displayFeatures)
                          DisplayFeature(
                            bounds: Rect.fromPoints(
                              feature.bounds.topLeft / factor,
                              feature.bounds.bottomRight / factor,
                            ),
                            type: feature.type,
                            state: feature.state,
                          ),
                      ],
                    ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
