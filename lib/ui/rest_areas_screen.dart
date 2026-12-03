import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/geo.dart';
import '../models/place.dart';
import '../state/app_controller.dart';

/// Rest and service areas (or, with [food], restaurants) ahead on my route
/// or around me. Tapping one adds it as the next stop.
class RestAreasScreen extends StatefulWidget {
  const RestAreasScreen({super.key, required this.app, this.food = false});

  final AppController app;
  final bool food;

  @override
  State<RestAreasScreen> createState() => _RestAreasScreenState();
}

class _RestAreasScreenState extends State<RestAreasScreen> {
  List<(Place, double)> _areas = const [];
  bool _loading = true;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = app.myPosition;
    final route = app.activeRoute, p = app.progress;
    // On a route (driving, or planning in the preview from the start).
    final navigating = route != null && ((app.mode == AppMode.navigating && p != null) || app.mode == AppMode.preview);
    final along0 = app.mode == AppMode.navigating ? (p?.distanceAlongM ?? 0) : 0.0;
    final cum = app.mode == AppMode.navigating
        ? app.routeCum
        : (route == null ? const <double>[] : cumulativeDistances(route.shape));
    final points = <GeoPoint>[];
    if (navigating) {
      // In the preview, look around the middle of the trip as well.
      final aheads = app.mode == AppMode.preview && cum.isNotEmpty
          ? [cum.last * 0.3, cum.last * 0.5, cum.last * 0.7, 100000.0]
          : [8000.0, 30000.0, 60000.0, 100000.0];
      for (final ahead in aheads) {
        final pts = shapeBetween(route.shape, cum, along0 + ahead, along0 + ahead + 1);
        if (pts.isNotEmpty) points.add(pts.first);
      }
    } else if (me != null) {
      points.add(app.approxPosition ?? me);
    }
    final found = widget.food ? await app.geocoding.foodPlaces(points) : await app.geocoding.restAreas(points);
    final out = <(Place, double)>[];
    for (final a in found) {
      if (navigating) {
        // Keep areas next to my road and ahead of me, by distance along it.
        final l = locateOnRoute(a.location, route.shape, cum);
        final best = l.offM, along = l.alongM;
        // Restaurants are rarely on the road itself: allow a short detour.
        if (best <= (widget.food ? 1500 : 400) && along > along0 + 200) out.add((a, along - along0));
      } else if (me != null) {
        out.add((a, distanceM(me, a.location)));
      }
    }
    out.sort((a, b) => a.$2.compareTo(b.$2));
    if (!mounted) return;
    setState(() {
      _areas = out;
      _loading = false;
    });
  }

  Future<void> _choose(Place a) async {
    Navigator.of(context).pop();
    if (app.mode == AppMode.navigating) {
      await app.addStopNow(a);
    } else if (app.mode == AppMode.preview) {
      await app.addStop(a);
    } else {
      await app.selectDestination(a);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final navigating = app.mode != AppMode.browse;
    final speed = app.lastFix?.speedMps ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(widget.food ? 'Manger en route' : 'Faire une pause')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          if (app.breakDue && !widget.food)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Vous roulez depuis plus de 2 heures. Une pause de 15 minutes réduit nettement la fatigue.',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (!_loading && _areas.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                widget.food
                    ? (navigating ? 'Aucun restaurant trouvé près du trajet.' : 'Aucun restaurant à proximité.')
                    : (navigating ? 'Aucune aire trouvée sur les 100 prochains km.' : 'Aucune aire à proximité.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          for (final (a, d) in _areas.take(15))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(
                    widget.food
                        ? Icons.restaurant_rounded
                        : a.name.toLowerCase().contains('service') || a.name.contains('Aire de')
                        ? Icons.local_cafe_rounded
                        : Icons.park_rounded,
                  ),
                  title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    [
                      'à ${formatDistance(d)}',
                      if (navigating && speed > 5) 'environ ${formatDuration(d / speed)}',
                      if (a.subtitle.isNotEmpty) a.subtitle,
                    ].join(' · '),
                  ),
                  trailing: Icon(
                    navigating ? Icons.add_location_alt_rounded : Icons.directions_rounded,
                    color: cs.primary,
                  ),
                  onTap: () => _choose(a),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
