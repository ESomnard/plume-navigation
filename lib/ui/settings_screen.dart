import 'package:flutter/material.dart';

import '../config.dart';
import '../models/place.dart';
import '../models/preferences.dart';
import '../state/app_controller.dart';
import '../state/convoy_controller.dart';
import 'convoy_screen.dart';
import 'error_log_screen.dart';
import 'my_data_screen.dart';
import 'search_screen.dart';
import 'trip_log_screen.dart';
import 'theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.app, this.convoy});

  final AppController app;
  final ConvoyController? convoy;

  static IconData _vehicleIcon(VehicleProfile v) => switch (v) {
    VehicleProfile.car => Icons.directions_car_rounded,
    VehicleProfile.motorcycle => Icons.two_wheeler_rounded,
    VehicleProfile.motorhome => Icons.rv_hookup_rounded,
    VehicleProfile.van => Icons.local_shipping_rounded,
    VehicleProfile.electric => Icons.electric_car_rounded,
    VehicleProfile.bicycle => Icons.pedal_bike_rounded,
    VehicleProfile.pedestrian => Icons.directions_walk_rounded,
  };

  static String _sizeSummary(VehicleSize v) {
    String n(double x) => x.toStringAsFixed(x == x.roundToDouble() ? 0 : 2).replaceAll('.', ',');
    return 'H ${n(v.height)} m · l ${n(v.width)} m · L ${n(v.length)} m · ${n(v.weight)} t';
  }

  static IconData _voiceIcon(VoiceVerbosity v) => switch (v) {
    VoiceVerbosity.off => Icons.volume_off_rounded,
    VoiceVerbosity.minimal => Icons.volume_down_rounded,
    VoiceVerbosity.normal => Icons.volume_up_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([app, ?convoy]),
      builder: (context, _) {
        final p = app.prefs;
        final cs = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(title: const Text('Réglages')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              const _Header('Mon véhicule'),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.95,
                children: [
                  for (final v in VehicleProfile.values)
                    _ChoiceTile(
                      icon: _vehicleIcon(v),
                      label: v.label,
                      selected: p.vehicle == v,
                      onTap: () => app.updatePrefs(p.copyWith(vehicle: v)),
                    ),
                ],
              ),
              if (p.size != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _Group(
                    children: [
                      ListTile(
                        leading: const _IconBubble(Icons.straighten_rounded),
                        title: Text(
                          p.customSize == null ? 'Gabarit standard' : 'Mon gabarit',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(_sizeSummary(p.size!)),
                        trailing: const Icon(Icons.edit_rounded),
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (_) => VehicleSizeSheet(app: app),
                        ),
                      ),
                    ],
                  ),
                ),
              if (p.trailerAllowed || p.vehicle == VehicleProfile.electric || p.vehicle == VehicleProfile.pedestrian)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _Group(
                    children: [
                      if (p.trailerAllowed)
                        _Switch(
                          icon: Icons.rv_hookup_rounded,
                          title: 'Remorque ou caravane',
                          subtitle: p.size != null
                              ? 'Ajoute 5 m de longueur, 90 km/h max, moins de petites rues'
                              : '90 km/h max pour l\'heure d\'arrivée, moins de petites rues et de demi-tours',
                          value: p.trailer,
                          onChanged: (v) => app.updatePrefs(p.copyWith(trailer: v)),
                        ),
                      if (p.vehicle == VehicleProfile.electric)
                        ListTile(
                          leading: const _IconBubble(Icons.battery_charging_full_rounded),
                          title: Text(
                            'Autonomie réelle : ${p.evRangeKm} km',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Slider(
                            value: p.evRangeKm.toDouble(),
                            min: 100,
                            max: 700,
                            divisions: 24,
                            label: '${p.evRangeKm} km',
                            onChanged: (v) => app.updatePrefs(p.copyWith(evRangeKm: v.round())),
                          ),
                        ),
                      if (p.vehicle == VehicleProfile.pedestrian)
                        _Switch(
                          icon: Icons.accessible_rounded,
                          title: 'Fauteuil roulant',
                          subtitle: 'Sans marches, pentes douces',
                          value: p.wheelchair,
                          onChanged: (v) => app.updatePrefs(p.copyWith(wheelchair: v)),
                        ),
                    ],
                  ),
                ),
              const _Header('Itinéraire'),
              _Group(
                children: [
                  _Switch(
                    icon: Icons.spa_rounded,
                    title: 'Rester sur les grands axes',
                    subtitle: 'Pas de raccourcis par les petites rues',
                    value: p.stayOnMainRoads,
                    onChanged: (v) => app.updatePrefs(p.copyWith(stayOnMainRoads: v)),
                  ),
                  _Switch(
                    icon: Icons.download_for_offline_rounded,
                    title: 'Carte du trajet hors ligne',
                    subtitle:
                        'Tout l\'itinéraire, sans limite de distance : environ 0,5 Mo par km '
                        '(50 Mo pour 100 km). De préférence en Wi-Fi.',
                    value: p.offlineRouteMap,
                    onChanged: (v) => app.updatePrefs(p.copyWith(offlineRouteMap: v)),
                  ),
                  _Switch(
                    icon: Icons.landscape_rounded,
                    title: 'Proposer un itinéraire « Balade »',
                    subtitle: p.vehicle == VehicleProfile.motorcycle
                        ? 'Toujours proposé à moto'
                        : 'Petites routes, sans autoroute, pour le plaisir',
                    value: p.wantsScenic,
                    onChanged: p.vehicle == VehicleProfile.motorcycle
                        ? (_) {}
                        : (v) => app.updatePrefs(p.copyWith(offerScenic: v)),
                  ),
                  _Switch(
                    icon: Icons.traffic_rounded,
                    title: 'Événements officiels (Bison Futé)',
                    subtitle: 'Accidents, travaux, routes fermées sur les grands axes, annoncés en route',
                    value: p.officialEvents,
                    onChanged: (v) => app.updatePrefs(p.copyWith(officialEvents: v)),
                  ),
                  if (p.vehicle.motorized)
                    _Switch(
                      icon: Icons.warning_amber_rounded,
                      title: 'Zones de danger',
                      subtitle:
                          'Liste officielle du ministère de l\'Intérieur'
                          '${app.dangerZoneDateLabel.isEmpty ? '' : ' (${app.dangerZoneDateLabel})'}, '
                          'mise à jour automatiquement. Annonce une zone de 300 m, 2 km ou 4 km, sans position du contrôle.',
                      value: p.dangerZones,
                      onChanged: (v) => app.updatePrefs(p.copyWith(dangerZones: v)),
                    ),
                  if (p.vehicle.motorized)
                    _Switch(
                      icon: Icons.speed_rounded,
                      title: 'Alerte de vitesse',
                      subtitle: 'Prévient une fois si vous dépassez la limite',
                      value: p.speedAlert,
                      onChanged: (v) => app.updatePrefs(p.copyWith(speedAlert: v)),
                    ),
                  if (p.vehicle.motorized)
                    _Switch(
                      icon: Icons.toll_rounded,
                      title: 'Éviter les péages',
                      value: p.avoidTolls,
                      onChanged: (v) => app.updatePrefs(p.copyWith(avoidTolls: v)),
                    ),
                  if (p.vehicle.motorized)
                    _Switch(
                      icon: Icons.add_road_rounded,
                      title: 'Éviter les autoroutes',
                      value: p.avoidHighways,
                      onChanged: (v) => app.updatePrefs(p.copyWith(avoidHighways: v)),
                    ),
                  _Switch(
                    icon: Icons.directions_boat_rounded,
                    title: 'Éviter les ferries',
                    value: p.avoidFerries,
                    onChanged: (v) => app.updatePrefs(p.copyWith(avoidFerries: v)),
                  ),
                ],
              ),
              const _Header('Voix'),
              Row(
                children: [
                  for (final v in VoiceVerbosity.values) ...[
                    Expanded(
                      child: SizedBox(
                        height: 84,
                        child: _ChoiceTile(
                          icon: _voiceIcon(v),
                          label: v.label,
                          selected: p.voice == v,
                          onTap: () => app.updatePrefs(p.copyWith(voice: v)),
                        ),
                      ),
                    ),
                    if (v != VoiceVerbosity.values.last) const SizedBox(width: 8),
                  ],
                ],
              ),
              const _Header('Carte'),
              Row(
                children: [
                  for (final m in MapTheme.values) ...[
                    Expanded(
                      child: SizedBox(
                        height: 84,
                        child: _ChoiceTile(
                          icon: switch (m) {
                            MapTheme.auto => Icons.brightness_auto_rounded,
                            MapTheme.light => Icons.light_mode_rounded,
                            MapTheme.dark => Icons.dark_mode_rounded,
                          },
                          label: m.label,
                          selected: p.mapTheme == m,
                          onTap: () => app.updatePrefs(p.copyWith(mapTheme: m)),
                        ),
                      ),
                    ),
                    if (m != MapTheme.values.last) const SizedBox(width: 8),
                  ],
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Auto : sombre la nuit (20 h – 7 h) ou si le téléphone est en mode sombre.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
              const _Header('Mes adresses'),
              _Group(
                children: [
                  for (final s in Shortcut.values)
                    ListTile(
                      leading: _IconBubble(shortcutIcon(s)),
                      title: Text(s.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        app.shortcuts[s]?.label ?? 'Non définie',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: app.shortcuts[s] == null
                          ? const Icon(Icons.add_rounded)
                          : IconButton(
                              tooltip: 'Supprimer',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => app.setShortcut(s, null),
                            ),
                      onTap: () async {
                        final place = await Navigator.of(context).push<Place>(
                          MaterialPageRoute(
                            builder: (_) => SearchScreen(app: app, pickFor: s),
                          ),
                        );
                        if (place != null) await app.setShortcut(s, place);
                      },
                    ),
                ],
              ),
              const _Header('Vie privée'),
              _Group(
                children: [
                  ListTile(
                    leading: const _IconBubble(Icons.shield_rounded, color: PlumeColors.mint),
                    title: const Text('Aucune pub, aucun traceur', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text(
                      'Votre position reste sur ce téléphone. Seuls le départ et l\'arrivée sont envoyés, '
                      'sans identifiant, pour calculer l\'itinéraire.',
                    ),
                    isThreeLine: true,
                  ),
                  _Switch(
                    icon: Icons.blur_on_rounded,
                    title: 'Arrondir ma position dans les recherches',
                    subtitle: 'À 100 m près pour les adresses, carburant, aires et signalements',
                    value: p.roundPosition,
                    onChanged: (v) => app.updatePrefs(p.copyWith(roundPosition: v)),
                  ),
                  _Switch(
                    icon: Icons.psychology_rounded,
                    title: 'Apprendre mes habitudes',
                    subtitle:
                        '${app.habits.trips.length} trajet${app.habits.trips.length > 1 ? 's' : ''} retenu${app.habits.trips.length > 1 ? 's' : ''} sur ce téléphone '
                        '(trajets habituels, heure de départ conseillée, ralentissements habituels)',
                    value: p.learnHabits,
                    onChanged: (v) => app.updatePrefs(p.copyWith(learnHabits: v)),
                  ),
                  if (app.habits.trips.isNotEmpty ||
                      app.habits.choices.isNotEmpty ||
                      app.trafficMemory.entries.isNotEmpty)
                    ListTile(
                      leading: const _IconBubble(Icons.delete_sweep_rounded),
                      title: const Text('Oublier mes habitudes', style: TextStyle(fontWeight: FontWeight.w600)),
                      onTap: app.forgetHabits,
                    ),
                  ListTile(
                    leading: const _IconBubble(Icons.folder_shared_rounded),
                    title: const Text('Mes données', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Ce qui est stocké, ce qui est envoyé, tout effacer'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => MyDataScreen(app: app, convoy: convoy),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const _IconBubble(Icons.receipt_long_rounded),
                    title: const Text('Journal du dernier trajet', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Pour signaler un bug après un essai sur route'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TripLogScreen(app: app))),
                  ),
                  ListTile(
                    leading: const _IconBubble(Icons.bug_report_rounded),
                    title: const Text('Erreurs de l\'application', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Gardées sur ce téléphone, à copier dans un rapport de bug'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ErrorLogScreen())),
                  ),
                  ListTile(
                    leading: const _IconBubble(Icons.history_rounded),
                    title: const Text('Effacer les récents', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${app.recents.length} destination${app.recents.length > 1 ? 's' : ''}'),
                    onTap: app.recents.isEmpty ? null : app.clearRecents,
                  ),
                ],
              ),
              if (convoy != null) ...[
                const _Header('Convoi'),
                _Group(
                  children: [
                    ListTile(
                      leading: const _IconBubble(Icons.dns_rounded),
                      title: const Text(
                        'Serveur Plume (convoi, signalements)',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(convoy!.serverUrl.isEmpty ? 'Non configuré' : convoy!.serverUrl),
                      trailing: const Icon(Icons.edit_rounded),
                      onTap: () async {
                        final url = await showServerDialog(context, convoy!.serverUrl);
                        if (url != null) await convoy!.setServerUrl(url);
                      },
                    ),
                  ],
                ),
              ],
              const _Header('À propos'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          PlumeMark(size: 44),
                          SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Plume GPS', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                              Text('Voyagez léger. Conduisez serein.'),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '© les contributeurs d\'OpenStreetMap (ODbL). Tuiles OpenFreeMap, itinéraires Valhalla, '
                        'recherche Photon. Prix des carburants : prix-carburants.gouv.fr. Bornes : IRVE '
                        '(data.gouv.fr). Événements routiers : Bison Futé. Zones de danger : ministère de l\'Intérieur (Licence Ouverte).\n\nLe conducteur reste responsable : respectez le code de la route et ne '
                        'manipulez pas le téléphone en roulant.',
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${AppConfig.valhallaUrl}\n${AppConfig.photonUrl}',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(height: 1, indent: 68), children[i]],
      ],
    ),
  );
}

class _IconBubble extends StatelessWidget {
  const _IconBubble(this.icon, {this.color});
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(icon, color: c, size: 20),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.icon, required this.title, this.subtitle, required this.value, required this.onChanged});

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: _IconBubble(icon),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    value: value,
    onChanged: onChanged,
  );
}

/// Big tappable tile for one-of-N choices (vehicle, voice).
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: selected ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: selected ? plumeShadow : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 28, color: selected ? cs.onPrimary : cs.primary),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: selected ? cs.onPrimary : null),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Edits the vehicle dimensions with large +/- steppers (no typing needed).
class VehicleSizeSheet extends StatefulWidget {
  const VehicleSizeSheet({super.key, required this.app});

  final AppController app;

  @override
  State<VehicleSizeSheet> createState() => _VehicleSizeSheetState();
}

class _VehicleSizeSheetState extends State<VehicleSizeSheet> {
  late VehicleSize _size = widget.app.prefs.size!;

  void _save() {
    final p = widget.app.prefs;
    final isDefault = _size == VehicleSize.defaultsFor(p.vehicle);
    widget.app.updatePrefs(isDefault ? p.copyWith(clearCustomSize: true) : p.copyWith(customSize: _size));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Gabarit du véhicule', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Pour éviter les ponts bas, rues étroites et limites de poids. Indiquez les valeurs '
              'de la carte grise, chargement compris.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 12),
            _Stepper(
              label: 'Hauteur',
              unit: 'm',
              value: _size.height,
              step: 0.05,
              min: 1.5,
              max: 4.5,
              onChanged: (v) => setState(() => _size = _size.copyWith(height: v)),
            ),
            _Stepper(
              label: 'Largeur',
              unit: 'm',
              value: _size.width,
              step: 0.05,
              min: 1.5,
              max: 2.6,
              onChanged: (v) => setState(() => _size = _size.copyWith(width: v)),
            ),
            _Stepper(
              label: 'Longueur',
              unit: 'm',
              value: _size.length,
              step: 0.1,
              min: 3,
              max: 18,
              onChanged: (v) => setState(() => _size = _size.copyWith(length: v)),
            ),
            _Stepper(
              label: 'Poids total',
              unit: 't',
              value: _size.weight,
              step: 0.1,
              min: 1,
              max: 19,
              onChanged: (v) => setState(() => _size = _size.copyWith(weight: v)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() => _size = VehicleSize.defaultsFor(widget.app.prefs.vehicle)!),
                  child: const Text('Valeurs types'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(onPressed: _save, child: const Text('Enregistrer')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.unit,
    required this.value,
    required this.step,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String unit;
  final double value;
  final double step;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  void _bump(int dir) {
    final v = ((value + dir * step) / step).round() * step;
    onChanged(double.parse(v.clamp(min, max).toStringAsFixed(2)));
  }

  @override
  Widget build(BuildContext context) {
    final digits = step < 0.1 ? 2 : 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          IconButton.filledTonal(
            tooltip: '$label moins',
            onPressed: value <= min ? null : () => _bump(-1),
            icon: const Icon(Icons.remove_rounded),
          ),
          SizedBox(
            width: 88,
            child: Text(
              '${value.toStringAsFixed(digits).replaceAll('.', ',')} $unit',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton.filledTonal(
            tooltip: '$label plus',
            onPressed: value >= max ? null : () => _bump(1),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }
}
