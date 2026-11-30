/// Central configuration. Every external endpoint can be overridden at build
/// time with `--dart-define`, so switching to self-hosted servers (see
/// `server/`) needs no code change:
///
///   flutter run --dart-define=PLUME_VALHALLA_URL=https://routing.example.org
///
/// The defaults point at free public instances that are fine for development
/// and a handful of testers, NOT for a public release (fair-use policies).
class AppConfig {
  AppConfig._();

  /// MapLibre style (vector tiles). OpenFreeMap: free, no API key, OSM data.
  static const styleUrl = String.fromEnvironment(
    'PLUME_STYLE_URL',
    defaultValue: 'https://tiles.openfreemap.org/styles/liberty',
  );

  /// Dark variant, used at night (see `useDarkMap`).
  static const darkStyleUrl = String.fromEnvironment(
    'PLUME_DARK_STYLE_URL',
    defaultValue: 'https://tiles.openfreemap.org/styles/dark',
  );

  /// Plume's own map look (day / night), built from the OpenFreeMap data
  /// by `tool/build_map_styles.dart`. Used unless a style URL is forced
  /// with `--dart-define=PLUME_STYLE_URL=...`.
  static const dayStyleAsset = 'assets/map/plume_day.json';
  static const nightStyleAsset = 'assets/map/plume_night.json';
  static const useBundledStyles = !bool.hasEnvironment('PLUME_STYLE_URL');

  /// Valhalla routing server (FOSSGIS public instance by default).
  static const valhallaUrl = String.fromEnvironment(
    'PLUME_VALHALLA_URL',
    defaultValue: 'https://valhalla1.openstreetmap.de',
  );

  /// Photon geocoder (komoot public instance by default).
  static const photonUrl = String.fromEnvironment('PLUME_PHOTON_URL', defaultValue: 'https://photon.komoot.io');

  /// Convoy server (see `server/convoy`). Empty: set it in the app
  /// (Réglages > Serveur du convoi), e.g. http://192.168.1.20:8090.
  static const convoyUrl = String.fromEnvironment('PLUME_CONVOY_URL', defaultValue: '');

  /// Real-time fuel prices (French open data, no key).
  static const fuelUrl = String.fromEnvironment(
    'PLUME_FUEL_URL',
    defaultValue: 'https://data.economie.gouv.fr/api/explore/v2.1/catalog/datasets/prix-des-carburants-en-france-flux-instantane-v2',
  );

  /// EV charging stations (consolidated IRVE registry, ODRE, no key).
  static const chargeUrl = String.fromEnvironment(
    'PLUME_CHARGE_URL',
    defaultValue: 'https://odre.opendatasoft.com/api/explore/v2.1/catalog/datasets/bornes-irve',
  );

  /// Official road events (Bison Futé, DATEX II, national road network).
  static const trafficEventsUrl = String.fromEnvironment(
    'PLUME_EVENTS_URL',
    defaultValue:
        'https://tipi.bison-fute.gouv.fr/bison-fute-ouvert/publicationsDIR/Evenementiel-DIR/grt/RRN/content.xml',
  );

  /// Live measured speeds on the national road network (Bison Futé open
  /// data, DATEX II, every 6 min) and the sensor locations.
  static const trafficSpeedsUrl = String.fromEnvironment(
    'PLUME_TRAFFIC_SPEEDS_URL',
    defaultValue: 'https://tipi.bison-fute.gouv.fr/bison-fute-ouvert/publicationsDIR/QTV-DIR/qtvDir.xml',
  );
  static const trafficSitesUrl = String.fromEnvironment(
    'PLUME_TRAFFIC_SITES_URL',
    defaultValue: 'https://tipi.bison-fute.gouv.fr/bison-fute-ouvert/publicationsDIR/QTV-DIR/refDir.csv',
  );

  /// Official list of fixed control points (danger zones), data.gouv.fr API.
  static const dangerZonesDatasetUrl = String.fromEnvironment(
    'PLUME_DANGER_ZONES_URL',
    defaultValue: 'https://www.data.gouv.fr/api/1/datasets/liste-des-radars-fixes-en-france/',
  );

  /// Generic client identifier (no personal data).
  static const userAgent = 'PlumeGPS/0.1 (development build)';

  /// Pilot region: France. Default camera on Paris.
  static const defaultLat = 48.8566;
  static const defaultLon = 2.3522;
  static const defaultZoom = 11.0;

  static const language = 'fr-FR';
}
