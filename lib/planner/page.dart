// What the planner's pages have in common: loading, scrolling and columns.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../theme.dart';
import '../widgets/common.dart';
import 'art.dart';
import 'store.dart';
import 'ui.dart';

/// Redraws with the planner. Until it has loaded there are placeholders, or
/// what went wrong. Without a connection a line above the page says so.
class WhenLoaded extends StatelessWidget {
  const WhenLoaded({super.key, required this.store, required this.builder});
  final PlannerStore store;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      if (store.loaded) {
        return Column(
          children: [
            if (store.offline) const _OfflineLine(),
            Expanded(key: const ValueKey('page'), child: builder(context)),
          ],
        );
      }
      if (store.error case final e?) {
        return Center(
          child: SingleChildScrollView(
            child: EmptyState(
              title: "Couldn't open your planner",
              text: e,
              mood: Mood.sleepy,
              action: PillButton(
                label: 'Try again',
                icon: Icons.refresh_rounded,
                onTap: store.load,
              ),
            ),
          ),
        );
      }
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        padding: EdgeInsets.all(16),
        child: SkeletonCards(count: 4),
      );
    },
  );
}

class _OfflineLine extends StatelessWidget {
  const _OfflineLine();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.cloud_off_rounded, size: 16, color: TC.muted),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              "You're offline. Changes are kept and sent later.",
              style: inter(size: 13, weight: FontWeight.w600, color: TC.muted),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The space beside a page's content.
double pageSide(double width) => width < 600 ? 14 : 22;

/// A page that scrolls as one, with pull to refresh. [builder] gets the width
/// there is for its content.
class PageScroll extends StatelessWidget {
  const PageScroll({
    super.key,
    required this.name,
    required this.store,
    required this.bottom,
    required this.builder,
    this.add,
  });
  final String name; // remembers how far it was scrolled
  final PlannerStore store;
  final double bottom; // room for the phone's bar
  final Add? add;
  final Widget Function(BuildContext context, double width) builder;

  @override
  Widget build(BuildContext context) => WithAdd(
    add: add,
    bottom: bottom,
    child: LayoutBuilder(
      builder: (context, c) {
        final side = pageSide(c.maxWidth);
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: RefreshIndicator(
            onRefresh: store.load,
            child: SingleChildScrollView(
              key: PageStorageKey('planner $name'),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                side,
                4,
                side,
                bottom + (WithAdd.shown(add, bottom) ? WithAdd.room : 0),
              ),
              child: builder(context, c.maxWidth - side * 2),
            ),
          ),
        );
      },
    ),
  );
}

/// What a page's "+" adds.
typedef Add = ({String label, VoidCallback onTap});

/// Phones: a round "+" over the page, in reach of the thumb. It's out of the
/// way while the page is read downwards.
class WithAdd extends StatefulWidget {
  const WithAdd({
    super.key,
    required this.add,
    required this.bottom,
    required this.child,
  });
  final Add? add;
  final double bottom;
  final Widget child;

  static const room = 60.0; // below the content, to get it clear of the "+"

  /// Only where there's the phone's bar: wider screens have their buttons in
  /// the page, and with the keyboard up there's no room.
  static bool shown(Add? add, double bottom) => add != null && bottom > 40;

  @override
  State<WithAdd> createState() => _WithAddState();
}

class _WithAddState extends State<WithAdd> {
  bool _away = false;

  bool _scrolled(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final away = switch (n.direction) {
      ScrollDirection.reverse => true,
      ScrollDirection.forward => false,
      ScrollDirection.idle => _away,
    };
    if (away != _away) setState(() => _away = away);
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: NotificationListener<UserScrollNotification>(
          onNotification: _scrolled,
          child: widget.child,
        ),
      ),
      if (WithAdd.shown(widget.add, widget.bottom))
        Positioned(
          right: 12,
          bottom: widget.bottom,
          child: IgnorePointer(
            ignoring: _away,
            child: ExcludeFocus(
              excluding: _away,
              child: AnimatedScale(
                scale: _away ? 0 : 1,
                duration: const Duration(milliseconds: 180),
                curve: easeOutSoft,
                child: Pressable(
                  onTap: widget.add!.onTap,
                  label: widget.add!.label,
                  radius: 29,
                  lift: false,
                  pressScale: .92,
                  // The rim keeps it apart from the cards under it.
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: TC.fill,
                      border: Border.all(color: TC.bg, width: 3),
                    ),
                    child: Icon(Icons.add_rounded, size: 27, color: TC.onBerry),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Cards under each other.
class CardColumn extends StatelessWidget {
  const CardColumn(this.cards, {super.key});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, c) in cards.indexed) ...[
        if (i > 0) const SizedBox(height: gap),
        c,
      ],
    ],
  );
}

/// Columns beside each other. A column's width is a share of what's left, or
/// fixed when [fixed] gives one for it.
class CardColumns extends StatelessWidget {
  const CardColumns(this.columns, {super.key, this.shares, this.fixed});
  final List<List<Widget>> columns;
  final List<int>? shares;
  final List<double?>? fixed;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, cards) in columns.indexed) ...[
        if (i > 0) const SizedBox(width: gap),
        if (fixed?[i] case final w?)
          SizedBox(width: w, child: CardColumn(cards))
        else
          Expanded(flex: shares?[i] ?? 1, child: CardColumn(cards)),
      ],
    ],
  );
}

/// Boxes of the same width side by side, as many as fit at [min] wide, and
/// the same height within a row.
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.width,
    required this.min,
    required this.children,
    this.max = 6,
  });
  final double width, min;
  final int max; // columns
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final n = ((width + gap) / (min + gap)).floor().clamp(1, max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i += n) ...[
          if (i > 0) const SizedBox(height: gap),
          EvenRow(
            space: gap,
            columns: n,
            children: [...children.skip(i).take(n)],
          ),
        ],
      ],
    );
  }
}
