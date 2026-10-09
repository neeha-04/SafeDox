import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'theme.dart';

void toast(BuildContext c, String m) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));
}

/// Gradient "S" logo used on the sign-in screens.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 72});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: kGrad,
          borderRadius: BorderRadius.circular(size * 0.28),
          border: Border.all(color: Colors.white.withOpacity(0.22), width: 1),
          boxShadow: [BoxShadow(color: kAccent.withOpacity(0.45), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Text('S', style: TextStyle(color: Colors.white, fontSize: size * 0.55, fontWeight: FontWeight.w700, fontFamily: kSerif)),
      );
}

/// Keeps content readable on tablets, foldables and desktop windows.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = 720});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}

/// Round initial used in the top bar instead of a text pill.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 34});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final t = name.trim();
    final initial = t.isEmpty ? '?' : t.substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: kGrad,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Text(initial, style: TextStyle(color: Colors.white, fontSize: size * 0.44, fontWeight: FontWeight.w700)),
    );
  }
}

/// Primary call-to-action with the brand gradient and a soft glow.
class GradientButton extends StatelessWidget {
  const GradientButton({super.key, required this.onPressed, required this.child});
  final VoidCallback? onPressed;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    return Opacity(
      opacity: on ? 1 : 0.6,
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          gradient: kGrad,
          borderRadius: BorderRadius.circular(16),
          boxShadow: on ? [BoxShadow(color: kAccentDeep.withOpacity(0.4), blurRadius: 22, offset: const Offset(0, 8))] : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: on
                ? () {
                    HapticFeedback.lightImpact();
                    onPressed!();
                  }
                : null,
            child: Center(
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600)),
    );
  }
}

enum Tone { ok, warn, danger, neutral, accent }

Color toneColor(Tone t) {
  switch (t) {
    case Tone.ok:
      return kOk;
    case Tone.warn:
      return kWarn;
    case Tone.danger:
      return kDanger;
    case Tone.accent:
      return kAccent;
    case Tone.neutral:
      return kMuted;
  }
}

/// Small coloured status label with an optional leading icon.
class StatusChip extends StatelessWidget {
  const StatusChip(this.text, {super.key, this.tone = Tone.neutral, this.icon});
  final String text;
  final Tone tone;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = toneColor(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: c.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 4)],
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// PDF / DOC badge shown at the left of every document row.
class FileBadge extends StatelessWidget {
  const FileBadge(this.filename, {super.key, this.dim = false});
  final String filename;
  final bool dim;
  @override
  Widget build(BuildContext context) {
    final lower = filename.toLowerCase();
    final isPdf = lower.endsWith('.pdf');
    final label = isPdf ? 'PDF' : 'DOC';
    final c = dim ? kMuted : (isPdf ? const Color(0xFFFF7A7A) : const Color(0xFF6FA8FF));
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withOpacity(0.14), borderRadius: BorderRadius.circular(13), border: Border.all(color: c.withOpacity(0.28))),
      child: dim
          ? Icon(Icons.lock_outline, size: 22, color: c)
          : Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: c)),
    );
  }
}

/// "●●○○○" style view counter: filled = views still available.
class ViewDots extends StatelessWidget {
  const ViewDots({super.key, required this.total, required this.left});
  final int total;
  final int left;
  @override
  Widget build(BuildContext context) {
    final n = total.clamp(1, 10);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < n; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: 16,
          height: 6,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: i < left ? kAccent : kRaised,
            border: Border.all(color: i < left ? kAccent : kBorderStrong, width: 1),
          ),
        ),
    ]);
  }
}

/// One document row used by Inbox, Sent and Downloads so they all look the same.
class DocCard extends StatelessWidget {
  const DocCard({
    super.key,
    required this.filename,
    required this.line,
    this.chips = const [],
    this.footer,
    this.trailing,
    this.onTap,
    this.dim = false,
    this.accent,
  });
  final String filename;
  final String line; // "from @alice" / "to @bob"
  final List<Widget> chips;
  final Widget? footer;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool dim;
  final Color? accent; // thin status bar on the left edge (green = saved, red = revoked, ...)

  @override
  Widget build(BuildContext context) {
    return Card(
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (accent != null) Container(width: 3.5, color: accent),
          Expanded(child: _body()),
        ]),
      ),
    );
  }

  Widget _body() {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FileBadge(filename, dim: dim),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: dim ? kMuted : Colors.white)),
                const SizedBox(height: 2),
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: kMuted)),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: chips),
                ],
                if (footer != null) ...[const SizedBox(height: 10), footer!],
              ]),
            ),
            if (trailing != null) trailing! else if (onTap != null && !dim) const Padding(padding: EdgeInsets.only(top: 12), child: Icon(Icons.chevron_right, color: kMuted)),
          ]),
        ),
      ),
    );
  }
}

/// Placeholder rows shown while a list loads (a gentle pulse instead of a lone spinner).
class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.count = 4});
  final int count;
  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _bar(double w, double h) => Container(width: w, height: h, decoration: BoxDecoration(color: kRaised, borderRadius: BorderRadius.circular(6)));

  @override
  Widget build(BuildContext context) {
    return ContentWidth(
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.45, end: 1).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(14),
          itemCount: widget.count,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, __) => Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(width: 46, height: 46, decoration: BoxDecoration(color: kRaised, borderRadius: BorderRadius.circular(13))),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_bar(170, 14), const SizedBox(height: 8), _bar(100, 11), const SizedBox(height: 12), _bar(130, 18)])),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Non-dismissable progress dialog whose text can change while it is open. Close it with Navigator.pop(context).
void showBusy(BuildContext c, ValueListenable<String> message) {
  showDialog(
    context: c,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 18),
          Expanded(child: ValueListenableBuilder<String>(valueListenable: message, builder: (_, m, __) => Text(m))),
        ]),
      ),
    ),
  );
}

void showBusyText(BuildContext c, String text) => showBusy(c, ValueNotifier<String>(text));

Future<bool> confirm(BuildContext c, {required String title, required String body, String yes = 'Confirm', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: danger ? const Color(0xFFC62F3F) : null),
          onPressed: () => Navigator.pop(d, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return r == true;
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.text, {super.key, this.title});
  final IconData icon;
  final String text;
  final String? title;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 112,
              height: 112,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [kAccent.withOpacity(0.18), kAccent.withOpacity(0.0)]),
              ),
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(color: kRaised, shape: BoxShape.circle, border: Border.all(color: kBorderStrong)),
                child: Icon(icon, size: 36, color: kAccent),
              ),
            ),
            const SizedBox(height: 14),
            if (title != null) ...[Text(title!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)), const SizedBox(height: 6)],
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, height: 1.5)),
          ]),
        ),
      );
}

class ErrorState extends StatelessWidget {
  const ErrorState(this.message, this.onRetry, {super.key});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_outlined, size: 48, color: kMuted),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(height: 1.4)),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(150, 46)),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ]),
        ),
      );
}

int nowSec() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

String? deadlineLabel(int? dl) {
  if (dl == null) return null;
  final left = dl - nowSec();
  if (left <= 0) return 'Expired';
  if (left < 86400) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(left ~/ 3600)}:${p(left % 3600 ~/ 60)}:${p(left % 60)} left';
  }
  final d = (left / 86400).ceil();
  return '$d day${d == 1 ? '' : 's'} left';
}


/// Smooth, platform-independent scrolling: iOS-style bounce everywhere, and touch-style dragging with a mouse or trackpad.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// Fades and slides a list row up the first time it appears (later rows start a little later).
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;
  @override
  Widget build(BuildContext context) {
    final ms = 320 + (index > 8 ? 8 : index) * 50;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 18), child: c)),
      child: child,
    );
  }
}

class Stat {
  const Stat(this.value, this.label, this.icon, [this.tone = Tone.accent]);
  final String value;
  final String label;
  final IconData icon;
  final Tone tone;
}

/// Row of small number tiles shown at the top of a list ("2 ready · 5 total").
class SummaryRow extends StatelessWidget {
  const SummaryRow(this.stats, {super.key});
  final List<Stat> stats;
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      for (var i = 0; i < stats.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [kRaised, kSurface], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kBorder),
            ),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: toneColor(stats[i].tone).withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
                child: Icon(stats[i].icon, size: 17, color: toneColor(stats[i].tone)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(stats[i].value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.1)),
                  Text(stats[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: kMuted)),
                ]),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }
}

/// Soft violet glow (top) and teal glow (bottom) behind the sign-in screen, matching the web app.
class AmbientGlow extends StatelessWidget {
  const AmbientGlow({super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Stack(fit: StackFit.expand, children: [
          Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.7, -1.0),
                radius: 1.1,
                colors: [Color(0x406C5CE7), Color(0x00070B14)],
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-1.0, 1.1),
                radius: 1.0,
                colors: [Color(0x242DD4BF), Color(0x00070B14)],
              ),
            ),
          ),
        ]),
      );
}
