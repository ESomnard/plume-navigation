import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/error_log.dart';

/// App errors kept on the phone (privacy-friendly crash reports): copied
/// into a bug report only by the user.
class ErrorLogScreen extends StatefulWidget {
  const ErrorLogScreen({super.key});

  @override
  State<ErrorLogScreen> createState() => _ErrorLogScreenState();
}

class _ErrorLogScreenState extends State<ErrorLogScreen> {
  final log = ErrorLog.instance;

  @override
  Widget build(BuildContext context) {
    final entries = log.entries.reversed.toList();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Erreurs'),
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
                await Clipboard.setData(ClipboardData(text: 'Plume GPS – erreurs\n\n${log.export()}'));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Erreurs copiées. Collez-les dans votre message.')));
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copier'),
            ),
      body: entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Aucune erreur enregistrée.\nSi l\'application plante, l\'erreur est notée ici, sans position, '
                  'et n\'est jamais envoyée automatiquement.',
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
                child: Text(entries[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ),
    );
  }
}
