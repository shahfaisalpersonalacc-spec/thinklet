// The app's pages and the ways between them: a sidebar on wide screens, a
// rail of icons on tablets, a floating bar on phones.
import 'package:flutter/material.dart';

import 'planner/art.dart';
import 'planner/focus_timer.dart';
import 'planner/page.dart' show pageSide;
import 'planner/ui.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// The names are remembered on the device, so keep them.
enum AppTab {
  today('Today', Icons.home_outlined, Icons.home_rounded, 'lilac'),
  calendar(
    'Calendar',
    Icons.calendar_month_outlined,
    Icons.calendar_month_rounded,
    'sky',
  ),
  tasks(
    'Tasks',
    Icons.check_circle_outline_rounded,
    Icons.check_circle_rounded,
    'mint',
  ),
  habits('Habits', Icons.eco_outlined, Icons.eco_rounded, 'mint'),
  goals('Goals', Icons.flag_outlined, Icons.flag_rounded, 'pink'),
  focus('Focus', Icons.timer_outlined, Icons.timer_rounded, 'peach'),
  insights('Insights', Icons.bar_chart_rounded, Icons.bar_chart_rounded, 'sky'),
  write('Write', Icons.edit_outlined, Icons.edit_rounded, 'lilac'),
  notes('Notes', Icons.book_outlined, Icons.book_rounded, 'butter'),

  /// Called Home before the planner came.
  home('Feed', Icons.forum_outlined, Icons.forum_rounded, 'butter');

  const AppTab(this.label, this.icon, this.filled, this.color);
  final String label;
  final IconData icon, filled;
  final String color;

  /// One of the planner's pages.
  bool get isPlanner => index <= insights.index;

  /// On the phone's bar; the others are behind More.
  static const onBar = [today, calendar, tasks, notes];
  static const behindMore = [habits, goals, focus, insights, write, home];
}

// ------------------------------------------------------------- wide screens

/// The pages down the left side: with names, or only their icons when
/// [slim].
class SideNav extends StatelessWidget {
  const SideNav({
    super.key,
    required this.tab,
    required this.onPick,
    required this.slim,
    this.tasksLeft = 0,
    this.onPlan,
  });
  final AppTab tab;
  final ValueChanged<AppTab> onPick;
  final bool slim;
  final int tasksLeft; // for today
  final VoidCallback? onPlan; // "Plan with Thinklet"; none: no card for it

  static double width(bool slim) => slim ? 76 : 232;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width(slim),
    child: LayoutBuilder(
      builder: (context, c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(slim ? 0 : 24, 20, 0, 12),
            child: Align(
              alignment: slim ? Alignment.center : Alignment.centerLeft,
              child: slim
                  ? const ThinkletLogo(size: 30)
                  : const Brand(web: true),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!slim) _group('Planner'),
                  for (final t in AppTab.values) ...[
                    if (t == AppTab.write)
                      slim
                          ? Container(
                              height: 1,
                              margin: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 9,
                              ),
                              color: TC.line,
                            )
                          : _group('Writing'),
                    _item(t),
                  ],
                ],
              ),
            ),
          ),
          if (!slim && onPlan != null && c.maxHeight > 790)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
              child: _planCard(),
            ),
        ],
      ),
    ),
  );

  Widget _group(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 7),
    child: Text(name, style: capsLabel()),
  );

  Widget _item(AppTab t) {
    final on = t == tab;
    final fg = on ? TC.onBerry : TC.muted;
    final left = t == AppTab.tasks ? tasksLeft : 0;
    final item = Semantics(
      selected: on,
      child: Pressable(
        onTap: () => onPick(t),
        label: t.label,
        radius: 16,
        lift: false,
        pressScale: .97,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: slim ? 46 : 42,
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          padding: EdgeInsets.symmetric(horizontal: slim ? 0 : 14),
          decoration: BoxDecoration(
            color: on ? TC.fill : TC.fill.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(16),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: slim
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Icon(on ? t.filled : t.icon, size: 21, color: fg),
                if (!slim) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      t.label,
                      maxLines: 1,
                      style: inter(
                        size: 14.5,
                        weight: on ? FontWeight.w700 : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  if (left > 0)
                    Container(
                      height: 22,
                      constraints: const BoxConstraints(minWidth: 22),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on
                            ? TC.onBerry.withValues(alpha: .18)
                            : TC.accentTint,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Text(
                        '$left',
                        style: inter(
                          size: 12,
                          weight: FontWeight.w700,
                          color: on ? TC.onBerry : TC.purple,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return slim
        ? Tooltip(message: t.label, preferBelow: false, child: item)
        : item;
  }

  Widget _planCard() {
    final tone = Pastel.of('lilac');
    return Pressable(
      onTap: onPlan,
      label: 'Plan with Thinklet',
      radius: 24,
      child: Container(
        height: 176,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tone.soft,
          borderRadius: BorderRadius.circular(24),
        ),
        child: CustomPaint(
          painter: DecoPainter(Deco.burst, tone.vivid.withValues(alpha: .3)),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Mascot(size: 64, prop: Prop.pencil),
                  const Spacer(),
                  Text(
                    'Too much on your mind?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: inter(
                      size: 14,
                      weight: FontWeight.w800,
                      color: Pastel.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Pastel.ink,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Text(
                      'Plan with Thinklet',
                      style: inter(
                        size: 13,
                        weight: FontWeight.w700,
                        color: const Color(0xFFFFFFFF),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line over a page: its name, then search and [buttons].
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.status,
    required this.onSearch,
    required this.buttons,
  });
  final String title;
  final String? subtitle;
  final Widget? status; // before the search
  final VoidCallback onSearch;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Padding(
      padding: EdgeInsets.symmetric(horizontal: pageSide(c.maxWidth)),
      child: SizedBox(
        height: 68,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: grotesk(size: 24, height: 1.25, spacing: -.6),
                    ),
                  ),
                  if (subtitle case final s?)
                    Text(
                      s,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(size: 13, height: 1.35, color: TC.muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (status case final s?)
              Padding(padding: const EdgeInsets.only(right: 8), child: s),
            if (c.maxWidth < 720)
              RoundIconButton(
                filled: true,
                border: true,
                icon: Icons.search_rounded,
                label: 'Search',
                onTap: onSearch,
              )
            else
              _search(c.maxWidth < 1000 ? 200 : 264),
            for (final b in buttons) ...[const SizedBox(width: 8), b],
          ],
        ),
      ),
    ),
  );

  Widget _search(double width) => Pressable(
    onTap: onSearch,
    label: 'Search',
    radius: 22,
    lift: false,
    pressScale: .98,
    child: Container(
      width: width,
      height: 44,
      padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
      decoration: BoxDecoration(
        color: TC.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: TC.edge),
      ),
      child: ExcludeSemantics(
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: 19, color: TC.muted),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Search or add',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(size: 14.5, color: TC.muted),
              ),
            ),
            if (!isTouch)
              Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: TC.track,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isApple ? '⌘ K' : 'Ctrl K',
                  style: inter(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: TC.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// What's left on the focus timer, shown while another page is open.
class TimerChip extends StatelessWidget {
  const TimerChip({super.key, required this.timer, required this.onTap});
  final FocusTimer timer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timer,
    builder: (context, _) => !timer.started
        ? const SizedBox.shrink()
        : Pressable(
            onTap: onTap,
            label: timer.isBreak ? 'Break, open Focus' : 'Focusing, open Focus',
            radius: 22,
            lift: false,
            child: Container(
              height: 44,
              padding: const EdgeInsets.fromLTRB(11, 0, 15, 0),
              decoration: BoxDecoration(
                color: NightCard.color,
                borderRadius: BorderRadius.circular(22),
              ),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProgressRing(
                      share: timer.share,
                      color: Pastel.of(timer.isBreak ? 'mint' : 'lilac').vivid,
                      track: const Color(0x33FFFFFF),
                      size: 24,
                      stroke: 3,
                      child: timer.running
                          ? null
                          : const Icon(
                              Icons.pause_rounded,
                              size: 12,
                              color: NightCard.text,
                            ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      timer.text,
                      style:
                          inter(
                            size: 14.5,
                            weight: FontWeight.w700,
                            color: NightCard.text,
                          ).copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
  );
}

// ------------------------------------------------------------------- phones

/// The phone's floating bar. The current page widens into a soft pill with
/// its name; More holds the pages that don't fit, and shows the open one.
class BottomNav extends StatelessWidget {
  const BottomNav({super.key, required this.tab, required this.onPick});
  final AppTab tab;
  final ValueChanged<AppTab> onPick;

  static const height = 60.0;

  /// The bar with the space above and under it.
  static const room = height + 20;

  @override
  Widget build(BuildContext context) {
    final tight = MediaQuery.sizeOf(context).width < 380;
    final inMore = !AppTab.onBar.contains(tab);
    return Container(
      height: height,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: TC.card,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: TC.edge),
        boxShadow: TC.shadow,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final t in AppTab.onBar)
              _item(
                t.label,
                t.icon,
                t.filled,
                t == tab,
                tight,
                () => onPick(t),
              ),
            _item(
              inMore ? tab.label : 'More',
              inMore ? tab.icon : Icons.grid_view_outlined,
              inMore ? tab.filled : Icons.grid_view_rounded,
              inMore,
              tight,
              () async {
                final t = await openMore(context, tab);
                if (t != null) onPick(t);
              },
              semantics: inMore ? '${tab.label}, more pages' : 'More pages',
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    String label,
    IconData icon,
    IconData filled,
    bool on,
    bool tight,
    VoidCallback onTap, {
    String? semantics,
  }) => Semantics(
    selected: on,
    child: Pressable(
      onTap: onTap,
      label: semantics ?? label,
      radius: 24,
      lift: false,
      pressScale: .94,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: easeOutSoft,
        height: 48,
        padding: EdgeInsets.symmetric(
          horizontal: on ? (tight ? 13 : 17) : (tight ? 10 : 13),
        ),
        decoration: BoxDecoration(
          color: on ? TC.track : TC.track.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(24),
        ),
        child: ExcludeSemantics(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: easeOutSoft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  on ? filled : icon,
                  size: 23,
                  color: on ? TC.ink : TC.muted,
                ),
                if (on) ...[
                  const SizedBox(width: 7),
                  Text(label, style: inter(size: 14, weight: FontWeight.w700)),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The pages behind More, as tiles. Returns the one picked.
Future<AppTab?> openMore(BuildContext context, AppTab current) => openSheet(
  context,
  builder: (context) => SheetBody(
    title: 'More',
    child: LayoutBuilder(
      builder: (context, c) => Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final t in AppTab.behindMore)
            SizedBox(
              width: (c.maxWidth - 20) / 3 - .01,
              child: Semantics(
                selected: t == current,
                child: Pressable(
                  onTap: () => Navigator.pop(context, t),
                  label: t.label,
                  radius: 22,
                  lift: false,
                  child: Container(
                    height: 96,
                    decoration: BoxDecoration(
                      color: Pastel.of(t.color).soft,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: t == current ? TC.ink : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: ExcludeSemantics(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(t.filled, size: 27, color: Pastel.ink),
                          const SizedBox(height: 7),
                          Text(
                            t.label,
                            style: inter(
                              size: 13.5,
                              weight: FontWeight.w700,
                              color: Pastel.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);
