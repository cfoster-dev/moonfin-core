import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

import 'overlay_sheet.dart';

const _kCardRadius = 20.0;
const _kCardMaxWidth = 700.0;
const kGwynBg = Color(0xFF0B1112);
const kGwynPanel = Color(0xE610191B);
const kGwynGreen = Color(0xFF34F5A5);
const kGwynGreenBorder = Color(0x4434F5A5);

/// Wolfhound mark + GWYN title used across all pre-Home auth screens.
Widget gwynBrandHeader({double iconSize = 56, double fontSize = 24}) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(iconSize * 0.24),
        child: Image.asset(
          'assets/gwyn-app-icon-locked-2026-12-06.webp',
          width: iconSize,
          height: iconSize,
          fit: BoxFit.cover,
        ),
      ),
      const SizedBox(width: 14),
      Text(
        'GWYN',
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 3.0,
        ),
      ),
    ],
  );
}

class LoginScaffold extends StatelessWidget {
  final double maxWidth;
  final Widget child;
  final Widget? header;
  final Widget? footer;

  const LoginScaffold({
    super.key,
    this.maxWidth = _kCardMaxWidth,
    this.header,
    this.footer,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return LoginBackdrop(
      child: Align(
        alignment: const Alignment(0, -0.6),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?header,
                Container(
                  decoration: BoxDecoration(
                    color: kGwynPanel,
                    borderRadius: AppRadius.circular(_kCardRadius),
                    border: Border.all(color: kGwynGreenBorder),
                  ),
                  padding: const EdgeInsets.all(32),
                  child: child,
                ),
                ?footer,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sign-in pages' background, for a page that lays itself out rather
/// than sitting in [LoginScaffold]'s card.
class LoginBackdrop extends StatelessWidget {
  final Widget child;

  const LoginBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kGwynBg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0B1112), Color(0xFF0F191B), Color(0xFF0B1112)],
          ),
        ),
        child: SafeArea(child: child),
      ),
    );
  }
}

/// Sign-in pages are opened with go, so the router has nothing to pop and Back
/// would offer to exit the app, or on newer Android close it outright. This
/// hands Back to [onBack] instead, unless a dialog sits on top of the page.
class SignInBackScope extends StatefulWidget {
  final VoidCallback onBack;
  final Widget child;

  const SignInBackScope({super.key, required this.onBack, required this.child});

  @override
  State<SignInBackScope> createState() => _SignInBackScopeState();
}

class _SignInBackScopeState extends State<SignInBackScope> {
  @override
  void initState() {
    super.initState();
    InlineBackInterceptor.push(_handleBack);
  }

  @override
  void dispose() {
    InlineBackInterceptor.remove(_handleBack);
    super.dispose();
  }

  bool _handleBack() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    widget.onBack();
    return true;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _handleBack();
    },
    child: widget.child,
  );
}
