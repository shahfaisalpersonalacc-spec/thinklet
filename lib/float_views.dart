// Floating a Home post or the Write box: helpers shared by both.
import 'package:flutter/material.dart';

import 'float_window.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// The Home post floating in the browser's little window, if any.
FloatPane? floatedPost;

/// The focus timer there, if any.
FloatPane? floatedTimer;

/// Windows app: the whole window shrinks to show [builder], on top of other
/// apps, until the back button is pressed.
Future<void> floatOnTop(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) async {
  final window = FloatWindow.instance;
  final navigator = Navigator.of(context);
  await window.enter();
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        backgroundColor: TC.card,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    RoundIconButton(
                      icon: Icons.open_in_full_rounded,
                      label: 'Back to app',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 14, weight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // No scrollbars in so small a window.
                Expanded(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: builder(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await window.exit();
}
