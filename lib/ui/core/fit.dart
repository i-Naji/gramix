import 'package:flutter/widgets.dart';

/// Smaller sizes for narrow phones.
extension Fit on BuildContext {
  bool get narrow => MediaQuery.sizeOf(this).shortestSide < 400;

  /// A tablet, with room for the tabs beside the page.
  bool get wide => MediaQuery.sizeOf(this).shortestSide >= 600;

  bool get low => MediaQuery.sizeOf(this).height < 700;

  /// A [size] on the screen, or the [small] one for a narrow phone.
  double fit(double size, double small) => narrow ? small : size;
}
