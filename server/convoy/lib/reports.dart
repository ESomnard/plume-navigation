/// Community road reports (Waze-style), with the README safeguards:
/// auto-expiry, multi-user confirmation, quick removal when others say it
/// is gone, no self-confirmation, rate limits, and a reliability score per
/// contributor (hashed IP, memory only): reports from someone whose reports
/// keep being denied stay hidden until another driver confirms them.
///
/// Police / speed-check reports are deliberately not supported: French law
/// restricts signalling them (to be reviewed with a lawyer first).
library;

import 'dart:math';

enum ReportType {
  accident(Duration(minutes: 45)),
  traffic(Duration(minutes: 30)),
  roadworks(Duration(hours: 6)),
  hazard(Duration(hours: 1)),
  stoppedVehicle(Duration(minutes: 30)),
  closure(Duration(hours: 3));

  const ReportType(this.ttl);
  final Duration ttl;

  static ReportType? byName(Object? n) {
    for (final t in values) {
      if (t.name == n) return t;
    }
    return null;
  }
}

class Report {
  Report(this.id, this.type, this.lat, this.lon, this.heading, this.createdAt, this.expiresAt, this.reporter);

  final String id;
  final ReportType type;
  final double lat, lon;
  final double? heading;
  final DateTime createdAt;
  DateTime expiresAt;
  DateTime lastConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int confirmations = 1;
  int denials = 0;

  /// Who reported / voted (hashed IPs, memory only) — no double votes.
  final String reporter;
  final Set<String> voters = {};

  Map<String, dynamic> toJson(DateTime now) => {
    'id': id,
    'type': type.name,
    'lat': lat,
    'lon': lon,
    'hdg': ?heading,
    'age': now.difference(createdAt).inSeconds,
    'confirmations': confirmations,
    'expiresIn': expiresAt.difference(now).inSeconds,
  };
}

class ReportResult {
  const ReportResult(this.report, {this.merged = false, this.error, this.status = 200});
  final Report? report;
  final bool merged;
  final String? error;
  final int status;
}

double _distM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371008.8;
  final dLat = (lat2 - lat1) * pi / 180, dLon = (lon2 - lon1) * pi / 180;
  final h = pow(sin(dLat / 2), 2) + cos(lat1 * pi / 180) * cos(lat2 * pi / 180) * pow(sin(dLon / 2), 2);
  return 2 * r * asin(min(1.0, sqrt(h)));
}

class ReportStore {
  ReportStore({
    this.mergeRadiusM = 150,
    this.deniesToRemove = 2,
    this.maxPerIpPerHour = 10,
    this.maxVotesPerIpPerHour = 60,
    this.maxBboxDeg = 1.5,
  });

  final double mergeRadiusM;
  final int deniesToRemove;
  final int maxPerIpPerHour;
  final int maxVotesPerIpPerHour;
  final double maxBboxDeg;

  final Map<String, Report> _reports = {};

  /// Reliability per contributor: +1 when another driver confirms one of
  /// their reports, -2 when one is removed as wrong. Clamped to [-10, 10].
  final Map<String, int> _trust = {};

  /// At or below this score, new reports need a confirmation to be shown.
  static const untrustedAt = -4;

  int trustOf(String who) => _trust[who] ?? 0;
  void _addTrust(String who, int d) => _trust[who] = (trustOf(who) + d).clamp(-10, 10);

  /// Shown to other drivers? Untrusted reporters need a confirmation.
  bool visible(Report r) => r.confirmations >= 2 || trustOf(r.reporter) > untrustedAt;
  final Map<String, List<DateTime>> _reportsByIp = {};
  final Map<String, List<DateTime>> _votesByIp = {};
  final _random = Random.secure();

  int get count => _reports.length;

  bool _allow(Map<String, List<DateTime>> m, String key, int max, DateTime now) {
    final l = m.putIfAbsent(key, () => []);
    l.removeWhere((t) => now.difference(t) > const Duration(hours: 1));
    if (l.length >= max) return false;
    l.add(now);
    return true;
  }

  String _id() => List.generate(12, (_) => 'abcdefghijkmnpqrstuvwxyz23456789'[_random.nextInt(32)]).join();

  /// A new report, or a confirmation of the same thing reported nearby.
  ReportResult add({
    required String who,
    required Object? type,
    required Object? lat,
    required Object? lon,
    Object? heading,
    required DateTime now,
  }) {
    final t = ReportType.byName(type);
    if (t == null) return const ReportResult(null, error: 'Type de signalement inconnu.', status: 400);
    if (lat is! num || lon is! num || lat.abs() > 90 || lon.abs() > 180) {
      return const ReportResult(null, error: 'Position invalide.', status: 400);
    }
    sweep(now);
    // Same type close by: count as a confirmation instead of a duplicate.
    for (final r in _reports.values) {
      if (r.type == t && _distM(r.lat, r.lon, lat.toDouble(), lon.toDouble()) < mergeRadiusM) {
        final v = vote(who: who, id: r.id, stillThere: true, now: now);
        return ReportResult(v.report ?? r, merged: true);
      }
    }
    if (!_allow(_reportsByIp, who, maxPerIpPerHour, now)) {
      return const ReportResult(null, error: 'Trop de signalements. Réessayez plus tard.', status: 429);
    }
    final h = heading is num && heading.isFinite ? heading.toDouble().remainder(360) : null;
    final r = Report(_id(), t, lat.toDouble(), lon.toDouble(), h, now, now.add(t.ttl), who)..voters.add(who);
    _reports[r.id] = r;
    return ReportResult(r, status: 201);
  }

  /// "Still there" extends the report; "gone" twice removes it.
  ReportResult vote({required String who, required String id, required bool stillThere, required DateTime now}) {
    sweep(now);
    final r = _reports[id];
    if (r == null) return const ReportResult(null, error: 'Signalement expiré.', status: 404);
    if (r.voters.contains(who)) return ReportResult(r); // already counted, no error
    if (!_allow(_votesByIp, who, maxVotesPerIpPerHour, now)) {
      return const ReportResult(null, error: 'Trop de votes.', status: 429);
    }
    r.voters.add(who);
    if (stillThere) {
      r.confirmations++;
      _addTrust(r.reporter, 1);
      r.lastConfirmedAt = now;
      // Extend by half a lifetime, never beyond two lifetimes from now.
      final extended = r.expiresAt.add(r.type.ttl ~/ 2);
      final cap = now.add(r.type.ttl * 2);
      r.expiresAt = extended.isAfter(cap) ? cap : extended;
    } else {
      r.denials++;
      // Recent "gone" votes matter more than old confirmations: 2-3 suffice.
      if (r.denials >= deniesToRemove && r.denials >= min(r.confirmations, 3)) {
        _reports.remove(id);
        // Removed quickly after being posted: probably a false report.
        if (r.confirmations <= 1) _addTrust(r.reporter, -2);
      }
    }
    return ReportResult(_reports[id]);
  }

  /// Reports inside a bounding box (limited size: no bulk download).
  (List<Report>, String?) inBox(List<double> box, DateTime now) {
    if (box.length != 4) return (const [], 'bbox=minLon,minLat,maxLon,maxLat attendu.');
    final [minLon, minLat, maxLon, maxLat] = box;
    if (maxLon - minLon > maxBboxDeg || maxLat - minLat > maxBboxDeg || maxLon < minLon || maxLat < minLat) {
      return (const [], 'Zone trop grande.');
    }
    sweep(now);
    return (
      [
        for (final r in _reports.values)
          if (r.lat >= minLat && r.lat <= maxLat && r.lon >= minLon && r.lon <= maxLon && visible(r)) r,
      ].take(300).toList(),
      null,
    );
  }

  void sweep(DateTime now) {
    _reports.removeWhere((_, r) => now.isAfter(r.expiresAt));
    for (final m in [_reportsByIp, _votesByIp]) {
      m.removeWhere((_, l) {
        l.removeWhere((t) => now.difference(t) > const Duration(hours: 1));
        return l.isEmpty;
      });
    }
  }
}
