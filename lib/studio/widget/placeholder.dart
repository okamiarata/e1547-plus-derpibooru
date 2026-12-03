import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Placeholder for a creator/characters section that has its drawer
/// entry and route but no real implementation yet (phase 1 of the
/// three-mode shell). Navigation never breaks: the page always
/// renders, with one line saying what the section will do.
///
/// Real implementations replace the destination's builder in
/// `lib/app/data/navigation.dart` in later phases; this page is
/// then deleted.
class StudioPlaceholderPage extends StatelessWidget {
  const StudioPlaceholderPage({
    super.key,
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.construction, size: 48),
              const SizedBox(height: 16),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(description, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
