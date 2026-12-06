import 'package:material_ui/material_ui.dart';

import '../models/evidence_citation.dart';

class CitationCard extends StatelessWidget {
  const CitationCard({required this.citation, super.key});

  final EvidenceCitation citation;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_rounded, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Text(
                  'Fuente',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              citation.title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text('${citation.section} · p. ${citation.pages}'),
            Text('Página PDF: ${citation.pdfPages}'),
            const SizedBox(height: 6),
            SelectableText(
              citation.url,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              citation.license,
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 8),
            Text(
              citation.translationNotice,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
