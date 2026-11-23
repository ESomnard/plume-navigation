import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_controller.dart';

/// Shows the last trip's event log, with a button to copy it into a bug
/// report. Nothing is sent anywhere automatically.
class TripLogScreen extends StatefulWidget {
  const TripLogScreen({super.key, required this.app});

  final AppController app;

  @override
  State<TripLogScreen> createState() => _TripLogScreenState();
}

class _TripLogScreenState extends State<TripLogScreen> {
  @override
  Widget build(BuildContext context) {
    final log = widget.app.log;
    final entries = log.entries;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Journal du trajet'),
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              tooltip: 'Effacer',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                await log.clear();
                if (mounted) setState(() {});
              },
            ),
        ],
      ),
      floatingActionButton: entries.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: log.export()));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Journal copié. Collez-le dans votre message.')));
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copier'),
            ),
      body: entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Aucun trajet enregistré.\nLe journal note les recalculs, pertes de GPS et de réseau '
                  'pendant le guidage, sans coordonnées GPS.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(entries[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
              ),
            ),
    );
  }
}
