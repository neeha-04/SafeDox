import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class _IntroPage {
  const _IntroPage(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

const List<_IntroPage> _pages = [
  _IntroPage(
    Icons.enhanced_encryption_outlined,
    'Sealed on your phone',
    'Every document is encrypted on this device before it leaves it. The server never sees the contents or the key.',
  ),
  _IntroPage(
    Icons.visibility_outlined,
    'You set the limits',
    'Choose how many times a document can be opened and when it expires. The count is enforced by a smart contract, not by trust.',
  ),
  _IntroPage(
    Icons.undo_outlined,
    'Take it back any time',
    'Revoke access or erase the stored file in one tap. Screenshots and screen recording are blocked while someone reads.',
  ),
];

/// Three-slide welcome shown once on the first launch, before sign-in.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _ctl = PageController();
  int _page = 0;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  bool get _last => _page == _pages.length - 1;

  void _next() {
    HapticFeedback.selectionClick();
    if (_last) {
      widget.onDone();
      return;
    }
    _ctl.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(children: [
        const AmbientGlow(),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(children: [
                SizedBox(
                  height: 52,
                  child: Row(children: [
                    const Spacer(),
                    if (!_last)
                      TextButton(
                        onPressed: widget.onDone,
                        child: const Text('Skip', style: TextStyle(color: kMuted)),
                      ),
                    const SizedBox(width: 8),
                  ]),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _ctl,
                    itemCount: _pages.length,
                    onPageChanged: (i) => setState(() => _page = i),
                    itemBuilder: (_, i) => _IntroSlide(_pages[i]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 22),
                  child: Column(children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var i = 0; i < _pages.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                          width: i == _page ? 24 : 8,
                          height: 8,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: i == _page ? kAccent : kBorder,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 24),
                    FilledButton(onPressed: _next, child: Text(_last ? 'Get started' : 'Next')),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _IntroSlide extends StatelessWidget {
  const _IntroSlide(this.page);
  final _IntroPage page;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: FadeSlideIn(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 128,
            height: 128,
            decoration: BoxDecoration(
              gradient: kGrad,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: kAccent.withOpacity(0.4), blurRadius: 40, offset: const Offset(0, 14))],
            ),
            child: Icon(page.icon, size: 58, color: Colors.white),
          ),
          const SizedBox(height: 38),
          Text(
            page.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: kSerif, fontSize: 30, fontWeight: FontWeight.w700, height: 1.15),
          ),
          const SizedBox(height: 14),
          Text(
            page.body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15.5, color: kMuted, height: 1.5),
          ),
        ]),
      ),
    );
  }
}
