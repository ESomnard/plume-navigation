import 'package:flutter/material.dart';

import '../services/error_log.dart';
import '../state/app_controller.dart';
import '../state/convoy_controller.dart';
import 'theme.dart';

/// Everything Plume keeps on this phone, and how to erase it. Nothing
/// listed here is ever sent to a server.
class MyDataScreen extends StatelessWidget {
  const MyDataScreen({super.key, required this.app, this.convoy});

  final AppController app;
  final ConvoyController? convoy;

  Future<void> _eraseAll(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Tout effacer ?'),
        content: const Text(
          'Réglages, adresses Maison/Travail, récents, habitudes, journal et erreurs seront supprimés de ce téléphone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PlumeColors.coral, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Effacer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (convoy?.active ?? false) await convoy!.leave();
    await app.eraseAllData();
    convoy?.forgetSettings();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Toutes vos données ont été effacées.')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final shortcuts = app.shortcuts.values.whereType<Object>().length;
        final rows = <(IconData, String, String)>[
          (Icons.tune_rounded, 'Réglages', 'Véhicule, options d\'itinéraire, voix, carte'),
          (Icons.home_rounded, 'Adresses enregistrées', '$shortcuts sur 2'),
          (Icons.history_rounded, 'Destinations récentes', '${app.recents.length} (10 au plus)'),
          (
            Icons.receipt_long_rounded,
            'Journal du dernier trajet',
            '${app.log.entries.length} lignes, sans coordonnées',
          ),
          (
            Icons.psychology_rounded,
            'Habitudes',
            app.prefs.learnHabits
                ? '${app.habits.trips.length} trajets (destination à 100 m près, heure, durée), 120 jours au plus'
                : 'Désactivé',
          ),
          (
            Icons.alt_route_rounded,
            'Chemins habituels',
            app.prefs.learnHabits
                ? '${app.favoritePaths.paths.length} chemins roulés (tracé simplifié), 180 jours au plus'
                : 'Désactivé',
          ),
          (
            Icons.traffic_rounded,
            'Ralentissements habituels',
            app.prefs.learnHabits
                ? '${app.trafficMemory.entries.length} morceaux de route (vitesse par heure et par sens), 180 jours au plus'
                : 'Désactivé',
          ),
          (Icons.bug_report_rounded, 'Erreurs de l\'application', '${ErrorLog.instance.entries.length}, sans position'),
          (Icons.groups_rounded, 'Convoi', 'Prénom affiché et adresse du serveur'),
          (Icons.download_for_offline_rounded, 'Carte hors ligne', 'Tuiles du dernier trajet, si l\'option est active'),
        ];
        return Scaffold(
          appBar: AppBar(title: const Text('Mes données')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              Text('Stocké uniquement sur ce téléphone :', style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    for (final (icon, title, sub) in rows)
                      ListTile(
                        leading: Icon(icon, color: cs.primary),
                        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(sub),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Envoyé à des serveurs, seulement quand c\'est nécessaire :',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              const Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.alt_route_rounded),
                      title: Text('Calcul d\'itinéraire'),
                      subtitle: Text('Départ, étapes et destination, sans identifiant.'),
                    ),
                    ListTile(
                      leading: Icon(Icons.search_rounded),
                      title: Text('Recherche d\'adresse, aires, carburant'),
                      subtitle: Text(
                        'Le texte tapé et votre position arrondie à 100 m pour trier les résultats '
                        '(réglable dans Vie privée).',
                      ),
                    ),
                    ListTile(
                      leading: Icon(Icons.traffic_rounded),
                      title: Text('Événements et vitesses Bison Futé'),
                      subtitle: Text(
                        'Le fichier national est téléchargé et filtré sur le téléphone : rien n\'est envoyé.',
                      ),
                    ),
                    ListTile(
                      leading: Icon(Icons.local_gas_station_rounded),
                      title: Text('Prix « J\'ai payé »'),
                      subtitle: Text('La station, le carburant et le prix, sans identifiant, gardés 3 jours.'),
                    ),
                    ListTile(
                      leading: Icon(Icons.groups_rounded),
                      title: Text('Convoi et signalements'),
                      subtitle: Text(
                        'Seulement si vous les utilisez. Positions gardées en mémoire, jamais enregistrées.',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: PlumeColors.coral),
                onPressed: app.mode == AppMode.navigating ? null : () => _eraseAll(context),
                icon: const Icon(Icons.delete_forever_rounded),
                label: const Text('Tout effacer'),
              ),
              if (app.mode == AppMode.navigating)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Disponible quand le guidage est arrêté.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
