import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../models/convoy.dart';
import '../navigation/convoy_tracker.dart';
import '../navigation/meeting_point.dart';
import '../services/convoy_service.dart';
import '../state/convoy_controller.dart';
import 'theme.dart';

Color colorFromHex(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x2F80ED;
  return Color(0xFF000000 | v);
}

/// Create or join a convoy, then see every vehicle and control sharing.
class ConvoyScreen extends StatelessWidget {
  const ConvoyScreen({super.key, required this.convoy});

  final ConvoyController convoy;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: convoy,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Convoi')),
        body: convoy.active ? _InConvoy(convoy: convoy) : _Start(convoy: convoy),
      ),
    );
  }
}

class _Start extends StatefulWidget {
  const _Start({required this.convoy});
  final ConvoyController convoy;

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  late final _name = TextEditingController(text: widget.convoy.myName);
  late final _code = TextEditingController(
    text: widget.convoy.pendingJoinCode == null ? '' : ConvoyService.displayCode(widget.convoy.pendingJoinCode!),
  );

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _editServer() async {
    final url = await showServerDialog(context, widget.convoy.serverUrl);
    if (url != null) await widget.convoy.setServerUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.convoy;
    final cs = Theme.of(context).colorScheme;
    final busy = c.status == ConvoyStatus.connecting;
    final noServer = c.serverUrl.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (c.pendingJoinCode != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              color: PlumeColors.mint.withValues(alpha: 0.15),
              child: const ListTile(
                leading: Icon(Icons.mark_email_read_rounded, color: PlumeColors.mint),
                title: Text('Invitation reçue', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('Indiquez votre prénom puis touchez « Rejoindre ».'),
              ),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
                  child: Icon(Icons.groups_rounded, color: cs.primary, size: 28),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'Roulez ensemble : chacun voit les autres véhicules, l\'écart en temps, '
                    'et reçoit une alerte si quelqu\'un se sépare.',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          maxLength: 24,
          decoration: _field(context, 'Votre prénom ou véhicule', Icons.badge_rounded),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: busy || noServer ? null : () => c.create(_name.text),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Créer un convoi'),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('ou rejoindre', style: TextStyle(color: cs.onSurfaceVariant)),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 4),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9-]')),
            LengthLimitingTextInputFormatter(7),
          ],
          decoration: _field(context, 'ABC-234', null),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy || noServer ? null : () => c.join(_code.text, _name.text),
          icon: const Icon(Icons.login_rounded),
          label: const Text('Rejoindre avec le code'),
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (c.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              c.error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.error),
            ),
          ),
        const SizedBox(height: 24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            noServer ? Icons.warning_amber_rounded : Icons.dns_rounded,
            color: noServer ? const Color(0xFFB45309) : cs.onSurfaceVariant,
          ),
          title: Text(noServer ? 'Aucun serveur de convoi configuré' : 'Serveur du convoi'),
          subtitle: Text(noServer ? 'Touchez pour indiquer son adresse' : c.serverUrl),
          onTap: _editServer,
        ),
        Text(
          'Vie privée : votre position n\'est partagée qu\'avec ce convoi, gardée en mémoire seulement, '
          'et effacée dès que vous quittez.',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  InputDecoration _field(BuildContext context, String hint, IconData? icon) => InputDecoration(
    hintText: hint,
    counterText: '',
    prefixIcon: icon == null ? null : Icon(icon),
    filled: true,
    fillColor: Theme.of(context).colorScheme.surface,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
  );
}

class _InConvoy extends StatelessWidget {
  const _InConvoy({required this.convoy});
  final ConvoyController convoy;

  Future<void> _meeting(BuildContext context, ConvoyController c) async {
    final messenger = ScaffoldMessenger.of(context);
    final List<MeetingOption> options;
    try {
      options = await c.findMeetingPoint();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))));
      return;
    }
    if (!context.mounted) return;
    final chosen = await showModalBottomSheet<MeetingOption>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text('Point de rendez-vous', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Classés pour que le trajet le plus long soit le plus court possible.',
              style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 8),
            for (final (i, o) in options.indexed)
              Card(
                child: ListTile(
                  leading: Icon(
                    i == 0 ? Icons.star_rounded : Icons.place_rounded,
                    color: i == 0 ? PlumeColors.mint : null,
                  ),
                  title: Text(o.place.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    [
                      'au plus ${formatDuration(o.worstS)} de route',
                      if (o.spreadS >= 120) 'attente max ${formatDuration(o.spreadS)}',
                      if (o.place.subtitle.isNotEmpty) o.place.subtitle,
                    ].join(' · '),
                  ),
                  onTap: () => Navigator.of(ctx).pop(o),
                ),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    // The organiser's destination is shared with the whole convoy.
    await c.app.selectDestination(chosen.place);
    if (context.mounted) Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text(c.isHost ? 'Rendez-vous proposé à tout le convoi.' : 'Itinéraire vers le rendez-vous.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = convoy;
    final cs = Theme.of(context).colorScheme;
    final gapsById = {for (final g in c.gaps) g.member.id: g};
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        // Invite code, big and easy to read aloud.
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text('Code du convoi', style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 4),
                SelectableText(
                  c.displayCode,
                  style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 4),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () async {
                    final link = c.inviteLink;
                    await SharePlus.instance.share(
                      ShareParams(
                        text:
                            'Rejoins mon convoi sur Plume GPS${link == null ? '' : ' : $link'}\n'
                            'Ou ouvre Convoi > Rejoindre, code ${c.displayCode}',
                      ),
                    );
                  },
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Inviter'),
                ),
                if (c.status == ConvoyStatus.reconnecting)
                  const Padding(padding: EdgeInsets.only(top: 8), child: Text('Connexion perdue, nouvelle tentative…')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _SharingCard(convoy: c),
        const SizedBox(height: 16),
        Text(
          '${c.vehicleCount} véhicule${c.vehicleCount > 1 ? 's' : ''}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final m in c.state.members) _MemberTile(member: m, isMe: m.id == c.myId, gap: gapsById[m.id]),
            ],
          ),
        ),
        if (c.state.destination != null) ...[
          const SizedBox(height: 16),
          ListTile(
            tileColor: cs.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            leading: const Icon(Icons.flag_rounded, color: PlumeColors.coral),
            title: const Text('Destination du convoi'),
            subtitle: Text(c.state.destination!.name),
          ),
        ] else if (c.isHost)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Choisissez une destination : elle sera proposée à tout le convoi.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: c.findingMeeting || c.vehicleCount < 2 ? null : () => _meeting(context, c),
          icon: c.findingMeeting
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.join_inner_rounded),
          label: const Text('Point de rendez-vous'),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: PlumeColors.coral),
          onPressed: () async {
            await c.leave();
            if (context.mounted) Navigator.of(context).pop();
          },
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Quitter le convoi'),
        ),
        if (c.isHost)
          TextButton(
            onPressed: () async {
              await c.leave(endForAll: true);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Terminer le convoi pour tout le monde'),
          ),
      ],
    );
  }
}

class _SharingCard extends StatelessWidget {
  const _SharingCard({required this.convoy});
  final ConvoyController convoy;

  @override
  Widget build(BuildContext context) {
    final c = convoy;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SwitchListTile(
            secondary: Icon(
              c.sharing ? Icons.share_location_rounded : Icons.location_disabled_rounded,
              color: c.sharing ? PlumeColors.mint : null,
            ),
            title: const Text('Partager ma position', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              c.autoPaused
                  ? 'En pause près de l\'arrivée'
                  : c.sharing
                  ? 'Visible par le convoi'
                  : 'Vous voyez les autres, ils ne vous voient pas',
            ),
            value: c.sharingWanted,
            onChanged: c.setSharing,
          ),
          const Divider(height: 1),
          SwitchListTile(
            secondary: const Icon(Icons.home_rounded),
            title: const Text('Masquer mon dernier kilomètre', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Ne révèle pas l\'adresse d\'arrivée'),
            value: c.hideLastKm,
            onChanged: c.setHideLastKm,
          ),
        ],
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({required this.member, required this.isMe, this.gap});
  final ConvoyMember member;
  final bool isMe;
  final ConvoyGap? gap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final m = member;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: colorFromHex(m.color),
        child: Text(
          m.name.isEmpty ? '?' : m.name.characters.first.toUpperCase(),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
      ),
      title: Text(
        '${m.name}${isMe ? ' (vous)' : ''}${m.isHost ? ' · organisateur' : ''}',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(isMe ? 'Votre véhicule' : describeMember(m, gap), style: TextStyle(color: cs.onSurfaceVariant)),
    );
  }
}

/// "2,1 km devant · 3 min", "Partage en pause", "Signal perdu"...
String describeMember(ConvoyMember m, ConvoyGap? g) {
  if (!m.sharing) return 'Partage en pause';
  if (m.position == null) return 'En attente de position…';
  if (m.isStale) return 'Signal perdu depuis ${((m.ageS ?? 0) / 60).round()} min';
  if (g == null) return 'Position partagée';
  final time = g.timeS < 60 ? 'moins d\'1 min' : '${(g.timeS / 60).round()} min';
  if (!g.onMyRoute) return '${formatDistance(g.distanceM)} · autre route';
  if (g.distanceM < 100) return 'Juste à côté';
  return '${formatDistance(g.distanceM)} ${g.ahead ? 'devant' : 'derrière'} · $time';
}

/// Asks for the convoy server address.
Future<String?> showServerDialog(BuildContext context, String current) {
  final ctrl = TextEditingController(text: current.isEmpty ? 'http://' : current);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Serveur du convoi'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'http://192.168.1.20:8090'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Pour essayer : lancez le serveur sur votre ordinateur (server/convoy) et '
            'indiquez son adresse sur le Wi-Fi.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: () => Navigator.pop(c, ctrl.text.trim()),
          child: const Text('Enregistrer'),
        ),
      ],
    ),
  );
}
