import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/geo.dart';
import '../models/place.dart';
import '../services/fuel_service.dart';
import '../state/app_controller.dart';
import 'theme.dart';

/// Cheapest stations near me or, when navigating, on my route ahead
/// (Waze-style fuel prices, from the official open data).
class FuelScreen extends StatefulWidget {
  const FuelScreen({super.key, required this.app});

  final AppController app;

  @override
  State<FuelScreen> createState() => _FuelScreenState();
}

class _FuelScreenState extends State<FuelScreen> {
  List<FuelStation> _stations = const [];
  final Map<FuelType, Map<(String, bool), double>> _deptAvg = {};
  Map<(String, FuelType), CommunityPrice> _community = const {};
  bool _loading = true;
  String? _error;

  AppController get app => widget.app;
  bool get _onRoute =>
      app.activeRoute != null &&
      ((app.mode == AppMode.navigating && app.progress != null) || app.mode == AppMode.preview);

  /// Where I am on the route (0 in the preview: still at the start).
  double get _along => app.mode == AppMode.navigating ? (app.progress?.distanceAlongM ?? 0) : 0;
  List<double>? _previewCum;
  List<double> get _cum =>
      app.mode == AppMode.navigating ? app.routeCum : (_previewCum ??= cumulativeDistances(app.activeRoute!.shape));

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
      final circles = _onRoute
          ? FuelService.corridor(app.activeRoute!.shape, _cum, _along)
          : [(app.approxPosition ?? me, 5.0)];
      final s = await app.fuel.search(circles);
      if (!mounted) return;
      _deptAvg.clear();
      setState(() => _stations = s);
      await Future.wait([_loadAverages(), _loadCommunity()]);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Department averages for the selected fuel (fallback for estimates).
  Future<void> _loadAverages() async {
    final fuel = app.fuelType;
    if (_deptAvg.containsKey(fuel) || _stations.isEmpty) return;
    final avg = await app.fuel.departmentAverages(fuel, {for (final s in _stations) s.department});
    if (mounted) setState(() => _deptAvg[fuel] = avg);
  }

  /// Drivers' prices from the Plume server, when one is configured.
  Future<void> _loadCommunity() async {
    if (app.plumeServer.isEmpty || _stations.isEmpty) return;
    final c = await app.communityFuel.list(app.plumeServer, _stations.map((s) => s.id));
    if (mounted) setState(() => _community = c);
  }

  /// "J'ai payé…": the price I just saw at the pump.
  Future<void> _reportPrice(FuelOption o) async {
    final messenger = ScaffoldMessenger.of(context);
    if (app.plumeServer.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Configurez le serveur Plume dans les réglages.')));
      return;
    }
    final price = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (_) => _PriceSheet(station: o.station.name, fuel: app.fuelType, initial: o.price),
    );
    if (price == null) return;
    try {
      await app.communityFuel.report(app.plumeServer, o.station.id, app.fuelType, price);
      app.log.add('Prix carburant envoyé');
      await _loadCommunity();
      messenger.showSnackBar(const SnackBar(content: Text('Merci ! Les autres conducteurs le verront.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _choose(FuelOption o) async {
    final place = Place(
      name: 'Station ${o.station.name}',
      subtitle: '${o.station.city} · ${_price(o.price)}',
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

  static String _price(double p) => '${p.toStringAsFixed(3).replaceAll('.', ',')} €';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final me = app.myPosition;
    final options = me == null
        ? const <FuelOption>[]
        : FuelService.rank(
            _stations,
            app.fuelType,
            me: me,
            reference: FuelReference(
              _stations,
              now: DateTime.now(),
              departmentAverages: _deptAvg[app.fuelType] ?? const {},
            ),
            route: _onRoute ? app.activeRoute!.shape : null,
            cum: _onRoute ? _cum : null,
            myAlongM: _onRoute ? _along : null,
            community: _community,
          );
    final cheapest = options.isEmpty ? null : options.first.price;
    final estimates = options.take(25).where((o) => o.info.isEstimate).length;
    final action = switch (app.mode) {
      AppMode.navigating => 'Ajouter en étape',
      AppMode.preview => 'Ajouter en étape',
      AppMode.browse => 'Y aller',
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(_onRoute ? 'Carburant sur ma route' : 'Carburant autour de moi'),
        actions: [IconButton(tooltip: 'Actualiser', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final f in FuelType.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(f.label),
                        selected: app.fuelType == f,
                        onSelected: (_) async {
                          await app.setFuelType(f);
                          await _loadAverages();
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
                  _onRoute
                      ? 'Aucune station ${app.fuelType.label} à moins de 3 km de détour sur les 60 prochains km.'
                      : 'Aucune station ${app.fuelType.label} à moins de 5 km.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            for (final o in options.take(25))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _StationCard(
                  option: o,
                  fuel: app.fuelType,
                  cheapest: o.price == cheapest,
                  onRoute: _onRoute,
                  action: action,
                  onTap: () => _choose(o),
                  onReport: () => _reportPrice(o),
                ),
              ),
            if (options.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Prix publiés par les stations sur prix-carburants.gouv.fr'
                  '${app.plumeServer.isNotEmpty ? ', ou payés par des conducteurs Plume (👥) quand ils sont plus récents. '
                            'Touchez « J\'ai payé » pour aider les autres.' : '.'}'
                  '${estimates > 0 ? ' ≈ = estimé : la station n\'a pas publié de prix récent, Plume utilise la médiane '
                            'des stations voisines du même type (autoroute ou route), ou la moyenne du département.' : ''}'
                  ' Vérifiez à la pompe.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StationCard extends StatelessWidget {
  const _StationCard({
    required this.option,
    required this.fuel,
    required this.cheapest,
    required this.onRoute,
    required this.action,
    required this.onTap,
    required this.onReport,
  });

  final VoidCallback onReport;
  final FuelOption option;
  final FuelType fuel;
  final bool cheapest;
  final bool onRoute;
  final String action;
  final VoidCallback onTap;

  static String ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 60) return 'il y a ${d.inMinutes.clamp(1, 59)} min';
    if (d.inHours < 48) return 'il y a ${d.inHours} h';
    return 'il y a ${d.inDays} j';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = option.station;
    final upd = s.updated[fuel];
    final estimate = option.info.isEstimate;
    final community = option.info.isCommunity;
    final last = option.info.lastKnown;
    final where = onRoute
        ? 'à ${formatDistance(option.distanceM)} · détour ${formatDistance(option.detourM ?? 0)}'
        : 'à ${formatDistance(option.distanceM)}';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${estimate ? '≈' : ''}${option.price.toStringAsFixed(estimate ? 2 : 3).replaceAll('.', ',')}',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: estimate ? cs.onSurfaceVariant : (cheapest ? PlumeColors.mint : null),
                    ),
                  ),
                  Text(
                    estimate ? 'estimé' : '€/L',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurfaceVariant,
                      fontWeight: estimate ? FontWeight.w700 : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (cheapest && !estimate) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: PlumeColors.mint.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Moins cher',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: PlumeColors.mint),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text('${s.city} · $where', maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [
                        if (community)
                          '👥 ${option.info.reports} conducteur${option.info.reports > 1 ? 's' : ''} ${ago(option.info.at!)}',
                        if (!estimate && !community && upd != null) 'Prix ${ago(upd)}',
                        if (estimate && last != null && upd != null)
                          'Dernier prix publié ${last.toStringAsFixed(3).replaceAll('.', ',')} ${ago(upd)}',
                        if (estimate && last == null) 'Aucun prix publié',
                        if (s.motorway) 'Autoroute',
                        if (s.open24h) '24 h/24',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'J\'ai payé…',
                onPressed: onReport,
                icon: Icon(Icons.edit_note_rounded, color: cs.onSurfaceVariant),
              ),
              Tooltip(
                message: action,
                child: Icon(
                  action == 'Y aller' ? Icons.directions_rounded : Icons.add_location_alt_rounded,
                  color: cs.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Price entry with big +/- buttons (no keyboard needed at the pump).
class _PriceSheet extends StatefulWidget {
  const _PriceSheet({required this.station, required this.fuel, required this.initial});
  final String station;
  final FuelType fuel;
  final double initial;

  @override
  State<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<_PriceSheet> {
  late int _milli = (widget.initial * 1000).round().clamp(500, 4000);

  void _add(int d) => setState(() => _milli = (_milli + d).clamp(500, 4000));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget step(int d, String label) => Expanded(
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
        onPressed: () => _add(d),
        child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('J\'ai payé le ${widget.fuel.label}', style: Theme.of(context).textTheme.titleLarge),
            Text(widget.station, style: TextStyle(color: cs.onSurfaceVariant)),
            const SizedBox(height: 16),
            Center(
              child: Text(
                '${(_milli / 1000).toStringAsFixed(3).replaceAll('.', ',')} €/L',
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                step(-100, '−0,10'),
                const SizedBox(width: 6),
                step(-10, '−0,01'),
                const SizedBox(width: 6),
                step(-1, '−0,001'),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                step(100, '+0,10'),
                const SizedBox(width: 6),
                step(10, '+0,01'),
                const SizedBox(width: 6),
                step(1, '+0,001'),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: () => Navigator.of(context).pop(_milli / 1000),
              child: const Text('Envoyer'),
            ),
            const SizedBox(height: 6),
            Text(
              'Envoyé sans identifiant : la station, le carburant et le prix seulement.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
