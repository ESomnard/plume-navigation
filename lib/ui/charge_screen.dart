import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/geo.dart';
import '../models/place.dart';
import '../services/charge_service.dart';
import '../state/app_controller.dart';
import 'theme.dart';

/// Charging stations around me or on my route (national IRVE registry).
/// For an electric vehicle with a route longer than its range, shows the
/// stations just before the battery runs low.
class ChargeScreen extends StatefulWidget {
  const ChargeScreen({super.key, required this.app});

  final AppController app;

  @override
  State<ChargeScreen> createState() => _ChargeScreenState();
}

class _ChargeScreenState extends State<ChargeScreen> {
  List<ChargeStation> _stations = const [];
  ChargePower _power = ChargePower.fast;
  bool _loading = true;
  String? _error;

  AppController get app => widget.app;

  bool get _onRoute =>
      app.activeRoute != null &&
      ((app.mode == AppMode.navigating && app.progress != null) || app.mode == AppMode.preview);
  double get _along => app.mode == AppMode.navigating ? (app.progress?.distanceAlongM ?? 0) : 0;

  /// Where the search window along the route starts (meters).
  double get _windowFrom {
    final needs = app.chargeNeeds;
    if (needs.isEmpty) return _along;
    return math.max(_along, needs.first - 70000);
  }

  double get _windowTo {
    final needs = app.chargeNeeds;
    return needs.isEmpty ? _along + 80000 : needs.first;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = app.myPosition;
    if (me == null) {
      setState(() {
        _loading = false;
        _error = 'Position inconnue : activez la localisation.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final boxes = _onRoute
          ? ChargeService.corridor(
              app.activeRoute!.shape,
              app.mode == AppMode.navigating ? app.routeCum : _cum(),
              _windowFrom,
              aheadM: _windowTo - _windowFrom,
            )
          : [(app.approxPosition ?? me, 5.0)];
      final s = await app.charge.search(boxes, minKw: _power.minKw);
      if (mounted) setState(() => _stations = s);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<double>? _cumCache;
  List<double> _cum() => _cumCache ??= cumulativeDistances(app.activeRoute!.shape);

  Future<void> _choose(ChargeOption o) async {
    final place = Place(
      name: 'Recharge ${o.station.name}',
      subtitle: '${o.station.powerLabel} · ${o.station.operator}',
      location: o.station.location,
    );
    Navigator.of(context).pop();
    if (app.mode == AppMode.navigating) {
      await app.addStopNow(place);
    } else if (app.mode == AppMode.preview) {
      await app.addStop(place);
    } else {
      await app.selectDestination(place);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final me = app.myPosition;
    final onRoute = _onRoute;
    final cum = onRoute ? (app.mode == AppMode.navigating ? app.routeCum : _cum()) : null;
    final options = me == null
        ? const <ChargeOption>[]
        : ChargeService.rank(
            _stations,
            me: me,
            minKw: _power.minKw,
            route: onRoute ? app.activeRoute!.shape : null,
            cum: cum,
            myAlongM: onRoute ? _windowFrom : null,
          );
    final needs = app.chargeNeeds;
    final action = app.mode == AppMode.browse ? 'Y aller' : 'Ajouter en étape';
    return Scaffold(
      appBar: AppBar(
        title: Text(onRoute ? 'Recharge sur ma route' : 'Recharge autour de moi'),
        actions: [IconButton(tooltip: 'Actualiser', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          if (onRoute && needs.isNotEmpty)
            Card(
              color: PlumeColors.coral.withValues(alpha: 0.12),
              child: ListTile(
                leading: const Icon(Icons.battery_alert_rounded, color: PlumeColors.coral),
                title: Text(
                  needs.length == 1 ? '1 recharge conseillée' : '${needs.length} recharges conseillées',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Avec ${app.prefs.evRangeKm} km '
                  'd\'autonomie, rechargez avant ${formatDistance(needs.first - _along)} '
                  '(30 km de réserve, recharge à 80 %).',
                ),
              ),
            ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in ChargePower.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(p.label),
                      selected: _power == p,
                      onSelected: (_) {
                        setState(() => _power = p);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null) Text(_error!, style: TextStyle(color: cs.error)),
          if (!_loading && _error == null && options.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                onRoute ? 'Aucune borne à moins de 2 km de la route sur ce tronçon.' : 'Aucune borne à moins de 5 km.',
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          for (final o in options.take(25))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (o.station.maxKw >= 50 ? PlumeColors.mint : cs.primary).withValues(alpha: 0.15),
                    child: Icon(
                      o.station.maxKw >= 50 ? Icons.bolt_rounded : Icons.ev_station_rounded,
                      color: o.station.maxKw >= 50 ? PlumeColors.mint : cs.primary,
                    ),
                  ),
                  title: Text(
                    o.station.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      '${o.station.powerLabel} · ${o.station.points} point${o.station.points > 1 ? 's' : ''}',
                      onRoute
                          ? 'à ${formatDistance(o.distanceM + _windowFrom - _along)} · détour ${formatDistance(o.detourM ?? 0)}'
                          : 'à ${formatDistance(o.distanceM)}',
                      if (o.station.operator.isNotEmpty) o.station.operator,
                      if (o.station.open24h) '24 h/24',
                      if (o.station.free) 'gratuit',
                    ].join(' · '),
                  ),
                  trailing: Tooltip(
                    message: action,
                    child: Icon(
                      action == 'Y aller' ? Icons.directions_rounded : Icons.add_location_alt_rounded,
                      color: cs.primary,
                    ),
                  ),
                  onTap: () => _choose(o),
                ),
              ),
            ),
          if (options.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Registre national des bornes (IRVE, data.gouv.fr). La disponibilité en temps réel n\'est pas '
                'connue : vérifiez dans l\'application de l\'opérateur.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}
