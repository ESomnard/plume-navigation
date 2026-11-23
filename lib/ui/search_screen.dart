import 'dart:async';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/geo.dart';
import '../models/preferences.dart';
import '../models/place.dart';
import '../navigation/intent_parser.dart';
import '../services/deep_links.dart';
import '../state/app_controller.dart';
import 'theme.dart';

/// Full-screen address search. Recents and shortcuts are stored on device
/// only. With [pickFor] set, the screen is used to choose a shortcut address
/// ("Maison", "Travail") and shortcuts are hidden.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.app, this.pickFor, this.title, this.initialQuery});

  final AppController app;
  final Shortcut? pickFor;

  /// Overrides the screen title (e.g. "Ajouter une étape").
  final String? title;

  /// Pre-filled text (e.g. an address shared by another app).
  final String? initialQuery;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Place> _results = const [];
  bool _loading = false;
  String? _error;
  int _requestId = 0;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    if (q != null && q.isNotEmpty) {
      _controller.text = q;
      _search(q);
    }
  }

  /// Understood request ("Lyon sans péage"): applies the options and
  /// searches only the destination.
  Future<void> _applyIntent(TripIntent i) async {
    if (i.changesSettings || i.style == RouteStyle.scenic) await app.updatePrefs(i.apply(app.prefs));
    app.tripWishes = (fuel: i.wantsFuel, charge: i.wantsCharge, pause: i.wantsBreak, style: i.style);
    final d = i.destination;
    if (d == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    _controller.text = d;
    _controller.selection = TextSelection.collapsed(offset: d.length);
    await _search(d);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(q));
    setState(() {});
  }

  Future<void> _search(String q) async {
    final id = ++_requestId;
    if (q.trim().length < 2) {
      setState(() {
        _results = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final r = await app.geocoding.search(q, near: app.approxPosition);
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = r;
        _error = null;
      });
    } catch (_) {
      if (!mounted || id != _requestId) return;
      setState(() => _error = 'Recherche indisponible. Vérifiez la connexion.');
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  Future<void> _pickShortcut(Shortcut s) async {
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => SearchScreen(app: app, pickFor: s),
      ),
    );
    if (place == null) return;
    await app.setShortcut(s, place);
    if (mounted) Navigator.of(context).pop(place);
  }

  String? _distanceTo(Place p) {
    final me = app.myPosition;
    return me == null ? null : formatDistance(distanceM(me, p.location));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final typing = _controller.text.trim().length >= 2;
    final picking = widget.pickFor != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? (picking ? 'Adresse ${widget.pickFor!.label.toLowerCase()}' : 'Où allez-vous ?')),
      ),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _SearchField(
              controller: _controller,
              loading: _loading,
              onChanged: _onChanged,
              onSubmitted: _search,
              onClear: () {
                _controller.clear();
                _onChanged('');
              },
            ),
            const SizedBox(height: 16),
            if (_error != null) _InfoCard(icon: Icons.wifi_off_rounded, text: _error!, color: cs.error),
            if (typing && !picking) ...[
              if (IntentParser.parse(_controller.text) case final i
                  when i.hasOptions && i.destination != _controller.text.trim())
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    color: cs.primary.withValues(alpha: 0.08),
                    child: ListTile(
                      leading: Icon(Icons.auto_awesome_rounded, color: cs.primary),
                      title: Text(
                        i.destination == null ? 'Compris' : 'Compris : ${i.destination}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(i.labels.join(' · ')),
                      trailing: FilledButton(onPressed: () => _applyIntent(i), child: const Text('Appliquer')),
                    ),
                  ),
                ),
              if (DeepLinks.parseCoordinates(_controller.text) case final c?)
                _Group(
                  children: [
                    _PlaceTile(
                      icon: Icons.my_location_rounded,
                      color: cs.primary,
                      place: Place(
                        name: 'Coordonnées',
                        subtitle: '${c.lat.toStringAsFixed(5)}, ${c.lon.toStringAsFixed(5)}',
                        location: c,
                      ),
                      trailing: _distanceTo(Place(name: '', location: c)),
                      onTap: () => Navigator.of(context).pop(
                        Place(
                          name: 'Coordonnées ${c.lat.toStringAsFixed(4)}, ${c.lon.toStringAsFixed(4)}',
                          location: c,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
            if (typing) ...[
              if (!_loading && _results.isEmpty && _error == null)
                const _InfoCard(icon: Icons.search_off_rounded, text: 'Aucun résultat. Essayez avec la ville.'),
              _Group(
                children: [
                  for (final p in _results)
                    _PlaceTile(
                      icon: Icons.place_rounded,
                      color: PlumeColors.coral,
                      place: p,
                      trailing: _distanceTo(p),
                      onTap: () => Navigator.of(context).pop(p),
                    ),
                ],
              ),
            ] else ...[
              if (!picking) ...[
                Row(
                  children: [
                    for (final s in Shortcut.values) ...[
                      Expanded(
                        child: _ShortcutCard(
                          shortcut: s,
                          place: app.shortcuts[s],
                          onTap: () {
                            final p = app.shortcuts[s];
                            if (p == null) {
                              _pickShortcut(s);
                            } else {
                              Navigator.of(context).pop(p);
                            }
                          },
                          onEdit: () => _pickShortcut(s),
                        ),
                      ),
                      if (s != Shortcut.values.last) const SizedBox(width: 12),
                    ],
                  ],
                ),
                const SizedBox(height: 24),
              ],
              if (app.recents.isNotEmpty) ...[
                Row(
                  children: [
                    Text('Récents', style: Theme.of(context).textTheme.titleMedium),
                    const Spacer(),
                    TextButton(onPressed: app.clearRecents, child: const Text('Effacer')),
                  ],
                ),
                _Group(
                  children: [
                    for (final p in app.recents)
                      _PlaceTile(
                        icon: Icons.history_rounded,
                        color: cs.onSurfaceVariant,
                        place: p,
                        trailing: _distanceTo(p),
                        onTap: () => Navigator.of(context).pop(p),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Les récents restent sur ce téléphone.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ] else
                const _InfoCard(
                  icon: Icons.touch_app_rounded,
                  text: 'Astuce : un appui long sur la carte choisit aussi une destination.',
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.loading,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool loading;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(18), boxShadow: plumeShadow),
      child: TextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Adresse, lieu, ville…',
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
          prefixIcon: Icon(Icons.search_rounded, color: cs.primary),
          suffixIcon: loading
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              : controller.text.isEmpty
              ? null
              : IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Effacer', onPressed: onClear),
        ),
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard({required this.shortcut, required this.place, required this.onTap, required this.onEdit});

  final Shortcut shortcut;
  final Place? place;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = place;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _RoundIcon(icon: shortcutIcon(shortcut), color: cs.primary),
                  const Spacer(),
                  if (p != null)
                    InkResponse(
                      onTap: onEdit,
                      radius: 18,
                      child: Icon(Icons.edit_rounded, size: 18, color: cs.onSurfaceVariant),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(shortcut.label, style: Theme.of(context).textTheme.titleMedium),
              Text(
                p?.name ?? 'Ajouter',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p == null ? cs.primary : cs.onSurfaceVariant, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData shortcutIcon(Shortcut s) => switch (s) {
  Shortcut.home => Icons.home_rounded,
  Shortcut.work => Icons.work_rounded,
};

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(height: 1, indent: 68), children[i]],
        ],
      ),
    );
  }
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({required this.icon, required this.color, required this.place, required this.onTap, this.trailing});

  final IconData icon;
  final Color color;
  final Place place;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) => ListTile(
    minVerticalPadding: 12,
    leading: _RoundIcon(icon: icon, color: color),
    title: Text(
      place.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
    subtitle: place.subtitle.isEmpty ? null : Text(place.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: trailing == null
        ? null
        : Text(trailing!, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
    onTap: onTap,
  );
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
    child: Icon(icon, color: color, size: 20),
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text, this.color});
  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: c),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: c)),
          ),
        ],
      ),
    );
  }
}
