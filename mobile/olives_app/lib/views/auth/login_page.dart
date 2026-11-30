import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    // White status-bar icons over the dark olive header.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            // Brand header
            Container(
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF2B6650), AppColors.olive, AppColors.oliveDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
              ),
              child: Stack(children: [
                const Positioned.fill(child: DecorCircles()),
                Padding(
                  padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 56, 24, 72),
                  child: Center(
                    child: Column(children: [
                      PopIn(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(34),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withAlpha(60), width: 1.5),
                          ),
                          child: const Icon(Icons.local_shipping_rounded, size: 46, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const FadeSlideIn(
                        index: 2,
                        child: Text('Olives Delivery',
                            style: TextStyle(
                                color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
                      ),
                      const SizedBox(height: 4),
                      FadeSlideIn(
                        index: 3,
                        child: Text('إدارة توصيل الفواتير',
                            style: TextStyle(color: Colors.white.withAlpha(210), fontSize: 16)),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
            // Form card, overlapping the header
            Transform.translate(
              offset: const Offset(0, -36),
              child: FadeSlideIn(
                index: 4,
                offset: 48,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Card(
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text('Sign in', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 4),
                          const Text('Use your company account.', style: TextStyle(color: AppColors.muted)),
                          const SizedBox(height: 20),
                          TextField(
                            controller: auth.usernameController,
                            decoration:
                                const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline)),
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: auth.passwordController,
                            obscureText: true,
                            decoration:
                                const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline)),
                            onSubmitted: (_) => auth.login(),
                          ),
                          AnimatedSize(
                            duration: Motion.medium,
                            curve: Motion.curve,
                            child: auth.error != null
                                ? ErrorBanner(auth.error!, margin: const EdgeInsets.only(top: 12))
                                : const SizedBox(width: double.infinity),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: auth.busy ? null : auth.login,
                            child: SwapIn(
                              child: auth.busy
                                  ? const SizedBox(
                                      key: ValueKey('busy'),
                                      height: 22,
                                      width: 22,
                                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                                  : const Row(key: ValueKey('idle'), mainAxisSize: MainAxisSize.min, children: [
                                      Text('Sign in'),
                                      SizedBox(width: 8),
                                      Icon(Icons.arrow_forward_rounded, size: 20),
                                    ]),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const FadeSlideIn(
              index: 6,
              child: Padding(
                padding: EdgeInsets.fromLTRB(32, 0, 32, 24),
                child: Text(
                  'Demo users: dispatcher · warehouse · accountant · manager · admin · driver1\nPassword: Pass@123',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.5),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
