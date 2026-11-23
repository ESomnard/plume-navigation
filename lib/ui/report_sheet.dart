import 'package:flutter/material.dart';

import '../core/format.dart';
import '../models/road_report.dart';
import '../state/community_controller.dart';
import 'report_style.dart';
import 'theme.dart';

/// Two taps to report: open, pick a big tile. Sent at the current position.
Future<void> showReportSheet(BuildContext context, CommunityController community) async {
  final kind = await showModalBottomSheet<ReportKind>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Signaler', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'À l\'endroit où vous êtes. Si possible, laissez un passager le faire.',
              style: TextStyle(fontSize: 13, color: Theme.of(c).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              children: [
                for (final k in ReportKind.values)
                  Material(
                    color: k.color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => Navigator.pop(c, k),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(k.icon, size: 38, color: k.color),
                          const SizedBox(height: 6),
                          Text(
                            k.label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (kind == null) return;
  final msg = await community.report(kind);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}

/// "Accident à 800 m" under the maneuver banner.
class ReportAheadChip extends StatelessWidget {
  const ReportAheadChip({super.key, required this.kind, required this.distanceM, this.official = false, this.detail});
  final ReportKind kind;
  final double distanceM;

  /// Official event (Bison Futé), with its short description.
  final bool official;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kind.color, width: 2),
          boxShadow: plumeShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(kind.icon, size: 20, color: kind.color),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${kind.label} à ${formatDistance(distanceM)}${official ? ' · Bison Futé' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (official && (detail ?? '').isNotEmpty)
                    Text(detail!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// After passing a report: one tap to confirm or remove it.
class StillThereCard extends StatelessWidget {
  const StillThereCard({super.key, required this.kind, required this.onAnswer});
  final ReportKind kind;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: plumeShadow,
      ),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Icon(kind.icon, color: kind.color),
          const SizedBox(width: 10),
          Expanded(
            child: Text('${kind.label} toujours là ?', style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          TextButton(onPressed: () => onAnswer(false), child: const Text('Non')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => onAnswer(true),
            child: const Text('Oui'),
          ),
        ],
      ),
    ),
  );
}
