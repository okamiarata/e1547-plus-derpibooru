import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §732: the one account page design/process shell —
/// Gallery/Manga (IdentityPage) and Streaming/
/// Multimedia Add, Edit and Sign in all build on this
/// exact widget (close bar, centered title, 520
/// column, 24 padding), never a lookalike copy.
class AccountPageShell extends StatelessWidget {
  const AccountPageShell({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return KeyboardDismisser(
      child: Scaffold(
        appBar: const DefaultAppBar(
          leading: PageCloseButton(),
          elevation: 0,
          showIdentitySwitcher: false,
        ),
        body: LimitedWidthLayout.builder(
          maxWidth: 520,
          builder: (context) => Center(
            child: ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Text(
                    context.tr(title),
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
