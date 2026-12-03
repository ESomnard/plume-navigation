import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../models/lanes.dart';
import '../models/nav_route.dart';
import '../models/place.dart';
import '../models/preferences.dart';
import '../models/traffic.dart';
import '../state/app_controller.dart';
import 'maneuver_icon.dart';
import 'fuel_screen.dart';
import 'search_screen.dart';
import 'charge_screen.dart';
import 'rest_areas_screen.dart';
import 'theme.dart';

/// Bottom sheet shown after choosing a destination: compares 1-3 routes and
/// starts the trip with one big button.
class RoutePreviewPanel extends StatelessWidget {
  const RoutePreviewPanel({super.key, required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dest = app.destination;
    return _Sheet(
      maxHeightFactor: 0.6,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: PlumeColors.coral.withValues(alpha: 0.14), shape: BoxShape.circle),
                child: const Icon(Icons.place_rounded, color: PlumeColors.coral),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dest?.name ?? '',
                      style: theme.textTheme.titleLarge?.copyWith(fontSize: 20),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if ((dest?.subtitle ?? '').isNotEmpty)
                      Text(
                        dest!.subtitle,
                        style: TextStyle(color: cs.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Fermer',
                onPressed: app.clearDestination,
              ),
            ],
          ),
          _StopsEditor(app: app),
          const SizedBox(height: 12),
          if (app.loadingRoutes)
            const _LoadingRoutes()
          else if (app.error != null)
            Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.error_outline_rounded, color: cs.error),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(app.error!, style: TextStyle(color: cs.error)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: app.computeRoutes,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Réessayer'),
                ),
              ],
            )
          else ...[
            for (var i = 0; i < app.routes.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _RouteCard(
                  route: app.routes[i],
                  accent: PlumeColors.forRouteIndex(i),
                  selected: i == app.selectedRoute,
                  onTap: () => app.selectRoute(i),
                ),
              ),
            _PreviewHints(app: app),
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 56,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: app.routes.isEmpty ? null : () => app.startNavigation(simulate: true),
                    child: const Tooltip(message: 'Simuler le trajet', child: Icon(Icons.play_arrow_rounded)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: app.routes.isEmpty ? null : () => app.startNavigation(),
                    icon: const Icon(Icons.navigation_rounded),
                    label: const Text('C\'est parti'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Stops between here and the destination: listed in driving order, each
/// removable, plus an "add a stop" button (up to [AppController.maxStops]).
class _StopsEditor extends StatelessWidget {
  const _StopsEditor({required this.app});

  final AppController app;

  Future<void> _add(BuildContext context) async {
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => SearchScreen(app: app, title: 'Ajouter une étape'),
      ),
    );
    if (place != null) await app.addStop(place);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < app.stops.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cs.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: PlumeColors.blue, width: 3),
                  ),
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Text(
                    app.stops[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Retirer l\'étape',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.remove_circle_outline_rounded, color: cs.onSurfaceVariant),
                  onPressed: app.loadingRoutes ? null : () => app.removeStop(i),
                ),
              ],
            ),
          ),
        if (app.stops.length < AppController.maxStops)
          Wrap(
            children: [
              if (app.stops.length >= 2)
                TextButton.icon(
                  onPressed: app.loadingRoutes || app.optimizingStops
                      ? null
                      : () async {
                          final msg = await app.optimizeStops();
                          if (msg != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                          }
                        },
                  icon: const Icon(Icons.auto_fix_high_rounded),
                  label: const Text('Optimiser l\'ordre'),
                ),
              TextButton.icon(
                onPressed: app.loadingRoutes ? null : () => _add(context),
                icon: const Icon(Icons.add_location_alt_rounded),
                label: Text(app.stops.isEmpty ? 'Ajouter une étape' : 'Autre étape'),
              ),
              TextButton.icon(
                onPressed: app.loadingRoutes
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FuelScreen(app: app))),
                icon: const Icon(Icons.local_gas_station_rounded),
                label: const Text('Essence'),
              ),
              TextButton.icon(
                onPressed: app.loadingRoutes
                    ? null
                    : () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute(builder: (_) => RestAreasScreen(app: app, food: true))),
                icon: const Icon(Icons.restaurant_rounded),
                label: const Text('Manger'),
              ),
              TextButton.icon(
                onPressed: app.loadingRoutes
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestAreasScreen(app: app))),
                icon: const Icon(Icons.local_cafe_rounded),
                label: const Text('Pause'),
              ),
            ],
          ),
      ],
    );
  }
}

class _LoadingRoutes extends StatelessWidget {
  const _LoadingRoutes();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      children: [
        const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
        const SizedBox(height: 12),
        Text(
          'Recherche des meilleurs itinéraires…',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ),
  );
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.route, required this.accent, required this.selected, required this.onTap});

  final NavRoute route;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tags = <String>[
      '${route.maneuverCount} manœuvres',
      if (route.traffic.delayS >= 60)
        'trafic +${formatDuration(route.traffic.delayS)}${route.traffic.slowdowns.every((s) => s.source == SlowdownSource.usual) ? ' (habituel)' : ''}',
      if (route.hasToll) 'péage',
      if (route.hasFerry) 'ferry',
    ];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: selected ? accent.withValues(alpha: 0.10) : cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: selected ? accent : Colors.transparent, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Same color as the line on the map.
                        Container(
                          width: 6,
                          height: 22,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)),
                        ),
                        Flexible(
                          child: Text(
                            '${formatDurationRange(route.durationWithTrafficS)} · ${formatDistance(route.lengthM)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _Pill(text: route.label, color: accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tags.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Arrivée', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  Text(
                    formatArrivalRange(route.durationWithTrafficS),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

/// Top banner during navigation: next maneuver in large type on deep ink,
/// readable at a glance.
class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({super.key, required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final m = app.nextManeuver;
    final p = app.progress;
    final street = app.nextIsStop
        ? 'Étape : ${app.stops.isEmpty ? '' : app.stops.first.name}'
        : (m?.streetNames.isNotEmpty ?? false)
        ? m!.streetNames.first
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: PlumeColors.ink,
            borderRadius: BorderRadius.circular(24),
            boxShadow: plumeShadow,
          ),
          padding: const EdgeInsets.fromLTRB(14, 14, 18, 14),
          child: Row(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: PlumeColors.blue, borderRadius: BorderRadius.circular(18)),
                child: Center(
                  child: ManeuverIcon(maneuver: m, size: 42, color: Colors.white),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p == null ? 'Recherche du GPS…' : formatDistance(p.distanceToManeuverM),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    if (m != null)
                      Text(
                        street ?? m.instruction,
                        style: const TextStyle(color: Color(0xFFC9D8EC), fontSize: 16, fontWeight: FontWeight.w500),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (m != null && (m.exitNumber != null || m.exitToward != null))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: _ExitSign(number: m.exitNumber, toward: m.exitToward),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (app.nextLanes case final lanes?) _LanesBar(lanes: lanes),
        if (app.rerouting) const _StatusChip(icon: Icons.alt_route_rounded, text: 'Nouvel itinéraire…'),
        if (app.offline) const _StatusChip(icon: Icons.cloud_off_rounded, text: 'Pas de réseau · itinéraire conservé'),
        if (app.gpsLost) const _StatusChip(icon: Icons.gps_off_rounded, text: 'GPS perdu · position estimée'),
        if (app.simulating) const _StatusChip(icon: Icons.play_circle_rounded, text: 'Simulation'),
      ],
    );
  }
}

/// Motorway-style exit sign: blue panel, exit number in a white box.
class _ExitSign extends StatelessWidget {
  const _ExitSign({this.number, this.toward});
  final String? number;
  final String? toward;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(color: const Color(0xFF1F5FBF), borderRadius: BorderRadius.circular(6)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (number != null)
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3)),
            child: Text(
              number!,
              style: const TextStyle(color: Color(0xFF1F5FBF), fontWeight: FontWeight.w900, fontSize: 13),
            ),
          ),
        if (toward != null)
          Flexible(
            child: Text(
              toward!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
      ],
    ),
  );
}

/// Lane guidance: one arrow per lane, the lanes to use in white.
class _LanesBar extends StatelessWidget {
  const _LanesBar({required this.lanes});
  final LaneSet lanes;

  static IconData _icon(String ind) => switch (ind) {
    'left' => Icons.turn_left_rounded,
    'right' => Icons.turn_right_rounded,
    'slight left' => Icons.turn_slight_left_rounded,
    'slight right' => Icons.turn_slight_right_rounded,
    'sharp left' => Icons.turn_sharp_left_rounded,
    'sharp right' => Icons.turn_sharp_right_rounded,
    'uturn' => Icons.u_turn_left_rounded,
    'merge to left' || 'merge to right' => Icons.merge_rounded,
    _ => Icons.straight_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final good = lanes.lanes.where((l) => l.valid).length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        label: '$good voie${good > 1 ? 's' : ''} sur ${lanes.lanes.length} vont dans votre direction',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: PlumeColors.ink,
            borderRadius: BorderRadius.circular(16),
            boxShadow: plumeShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < lanes.lanes.length; i++) ...[
                if (i > 0) Container(width: 1, height: 28, color: const Color(0x33FFFFFF)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    _icon(
                      lanes.lanes[i].valid
                          ? (lanes.lanes[i].validIndication ?? lanes.lanes[i].indications.firstOrNull ?? 'straight')
                          : (lanes.lanes[i].indications.firstOrNull ?? 'straight'),
                    ),
                    size: 30,
                    color: lanes.lanes[i].preferred
                        ? Colors.white
                        : lanes.lanes[i].valid
                        ? const Color(0xB3FFFFFF)
                        : const Color(0x40FFFFFF),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: plumeShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: PlumeColors.blue),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}

/// Bottom bar during navigation: arrival time first (what drivers check),
/// then remaining time and distance.
class NavigationBottomBar extends StatelessWidget {
  const NavigationBottomBar({super.key, required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final p = app.progress;
    final cs = Theme.of(context).colorScheme;
    if (p != null && p.arrived) {
      return _Sheet(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: PlumeColors.mint.withValues(alpha: 0.15), shape: BoxShape.circle),
                  child: const Icon(Icons.flag_rounded, color: PlumeColors.mint, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Vous êtes arrivé', style: Theme.of(context).textTheme.titleLarge),
                      if (app.destination != null)
                        Text(
                          app.destination!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: app.stopNavigation, child: const Text('Terminer')),
          ],
        ),
      );
    }
    return _Sheet(
      child: Row(
        children: [
          _RoundButton(
            tooltip: app.muted ? 'Réactiver la voix' : 'Couper la voix',
            icon: app.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            background: cs.surfaceContainerHighest,
            foreground: app.muted ? cs.error : cs.primary,
            onPressed: app.toggleMute,
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => shareArrival(app),
              child: Tooltip(
                message: 'Partager mon heure d\'arrivée',
                child: _LiveEta(app: app),
              ),
            ),
          ),
          _RoundButton(
            tooltip: 'Arrêter la navigation',
            icon: Icons.close_rounded,
            background: PlumeColors.coral,
            foreground: Colors.white,
            onPressed: () => _confirmStop(context),
          ),
        ],
      ),
    );
  }

  /// One accidental tap should not end the trip.
  Future<void> _confirmStop(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Arrêter le guidage ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Continuer')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PlumeColors.coral, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Arrêter'),
          ),
        ],
      ),
    );
    if (ok == true) await app.stopNavigation();
  }
}

/// Opens the system share sheet (SMS, WhatsApp…) with my arrival time.
Future<void> shareArrival(AppController app) async {
  final eta = app.eta, p = app.progress;
  if (eta == null || p == null) return;
  app.log.add('Heure d\'arrivée partagée');
  await SharePlus.instance.share(
    ShareParams(
      text: arrivalMessage(destination: app.destination?.name ?? '', eta: eta, remainingM: p.remainingM),
    ),
  );
}

/// Single arrival time that follows the trip live ("Arrivée 21:32"), the
/// time left until then, and how it moved since departure (+4 min in coral
/// when running late, -2 min in mint when ahead).
class _LiveEta extends StatelessWidget {
  const _LiveEta({required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = app.progress;
    final eta = app.eta;
    if (p == null || eta == null) {
      return Text(
        'Calcul de l\'arrivée…',
        textAlign: TextAlign.center,
        style: TextStyle(color: cs.onSurfaceVariant),
      );
    }
    final now = DateTime.now();
    final left = eta.difference(now).inSeconds.toDouble().clamp(0.0, double.infinity);
    final driftMin = app.etaDrift.inSeconds / 60;
    final showDrift = driftMin.abs() >= 2;
    final late = driftMin > 0;
    final slow = app.nextSlowdown;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                'Arrivée ',
                style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
                child: Text(
                  formatClock(eta),
                  key: ValueKey(formatClock(eta)),
                  semanticsLabel: 'Arrivée estimée à ${formatClock(eta)}',
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: PlumeColors.mint),
                ),
              ),
              if (showDrift) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: (late ? PlumeColors.coral : PlumeColors.mint).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${late ? '+' : '−'}${driftMin.abs().round()} min',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: late ? PlumeColors.coral : PlumeColors.mint,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Live: recomputed every 2 s from the real pace, route checked
            // every 2 min from the current position.
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(right: 5),
              decoration: BoxDecoration(
                color: app.offline || app.rerouting ? cs.onSurfaceVariant : PlumeColors.mint,
                shape: BoxShape.circle,
              ),
            ),
            Flexible(
              child: Text(
                '${formatDuration(left)} · ${formatDistance(p.remainingM)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.ios_share_rounded, size: 15, color: cs.primary),
          ],
        ),
        if (slow != null && slow.inM < 30000)
          Text(
            '${slow.slowdown.source == SlowdownSource.usual ? 'Ralentissement habituel' : 'Ralentissement'} '
            'dans ${formatDistance(slow.inM)} · +${formatDuration(slow.slowdown.delayS)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: PlumeColors.coral),
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: background,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(width: 56, height: 56, child: Icon(icon, color: foreground, size: 28)),
      ),
    ),
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.child, this.maxHeightFactor});
  final Widget child;

  /// When set, the sheet never grows beyond this share of the screen and
  /// its content scrolls (many routes and stops on a small phone).
  final double? maxHeightFactor;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      boxShadow: plumeShadow,
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (maxHeightFactor == null)
              child
            else
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor!),
                child: SingleChildScrollView(child: child),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Speed limit sign (red circle) with the current speed underneath; the
/// speed turns red when more than 5 km/h over the limit. Hidden when the
/// limit is unknown: no sign is better than a wrong one.
class SpeedLimitSign extends StatelessWidget {
  const SpeedLimitSign({super.key, required this.limitKph, required this.speedKph});

  final int? limitKph;
  final double speedKph;

  @override
  Widget build(BuildContext context) {
    final limit = limitKph;
    final speed = speedKph.round();
    final over = limit != null && speed > limit + 5;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (limit != null)
          Semantics(
            label: 'Limite $limit kilomètres heure',
            child: Container(
              width: 58,
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFD32F2F), width: 6),
                boxShadow: plumeShadow,
              ),
              child: Text(
                '$limit',
                style: TextStyle(fontSize: limit >= 100 ? 18 : 22, fontWeight: FontWeight.w800, color: Colors.black),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Container(
          width: 58,
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: over ? const Color(0xFFD32F2F) : Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: plumeShadow,
          ),
          child: Column(
            children: [
              Text(
                '$speed',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: over ? Colors.white : null),
              ),
              Text(
                'km/h',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: over ? Colors.white70 : null),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Extras under the route cards: departure time learnt from my trips,
/// charging needed for an electric car, and what I asked in plain words
/// ("avec une pause", "faire le plein").
class _PreviewHints extends StatelessWidget {
  const _PreviewHints({required this.app});
  final AppController app;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final advice = app.departureAdvice;
    final needs = app.chargeNeeds;
    final w = app.tripWishes;
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    final vehicle = app.prefs.vehicle;
    final chips = <Widget>[
      // Walking / cycling times are far longer than driving ones: make the
      // active profile obvious, with a one-tap way back to the car.
      if (!vehicle.motorized)
        ActionChip(
          avatar: Icon(
            vehicle == VehicleProfile.pedestrian ? Icons.directions_walk_rounded : Icons.pedal_bike_rounded,
            size: 18,
            color: PlumeColors.coral,
          ),
          label: Text('Temps ${vehicle == VehicleProfile.pedestrian ? 'à pied' : 'à vélo'} · passer en voiture'),
          onPressed: () async {
            await app.updatePrefs(app.prefs.copyWith(vehicle: VehicleProfile.car));
            await app.computeRoutes();
          },
        ),
      if (needs.isNotEmpty || w.charge)
        ActionChip(
          avatar: Icon(Icons.ev_station_rounded, size: 18, color: needs.isNotEmpty ? PlumeColors.coral : null),
          label: Text(
            needs.isEmpty
                ? 'Ajouter une recharge'
                : '${needs.length} recharge${needs.length > 1 ? 's' : ''} conseillée${needs.length > 1 ? 's' : ''}',
          ),
          onPressed: () => open(ChargeScreen(app: app)),
        ),
      if (w.fuel)
        ActionChip(
          avatar: const Icon(Icons.local_gas_station_rounded, size: 18),
          label: const Text('Ajouter une station'),
          onPressed: () => open(FuelScreen(app: app)),
        ),
      if (w.pause)
        ActionChip(
          avatar: const Icon(Icons.local_cafe_rounded, size: 18),
          label: const Text('Ajouter une pause'),
          onPressed: () => open(RestAreasScreen(app: app)),
        ),
    ];
    if (advice == null && chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (advice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(advice, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  ),
                ],
              ),
            ),
          if (chips.isNotEmpty) Wrap(spacing: 8, runSpacing: 4, children: chips),
        ],
      ),
    );
  }
}

/// "Zone de danger · encore 1,2 km" while driving through one. Shows no
/// device position or type (French rules).
class DangerZoneChip extends StatelessWidget {
  const DangerZoneChip({super.key, required this.leftM});
  final double leftM;

  static const color = Color(0xFFE8890C);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20), boxShadow: plumeShadow),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.warning_amber_rounded, size: 20, color: Colors.white),
            const SizedBox(width: 8),
            Text(
              'Zone de danger · encore ${formatDistance(leftM)}',
              semanticsLabel: 'Zone de danger, encore ${formatDistance(leftM)}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    ),
  );
}
