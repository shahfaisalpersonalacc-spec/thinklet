import 'package:flutter/widgets.dart';

import 'native_text_area.dart';

// Not a browser: callers check useNativeTextArea and use TextField instead.
Widget nativeTextAreaView(NativeTextArea config) => const SizedBox.shrink();

void focusNativeTextArea(TextEditingController controller) {}
