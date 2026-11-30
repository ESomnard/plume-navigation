# Plume GPS — Plan de tâches

Découpage du README en tâches concrètes. Légende : `[x]` fait · `[~]` partiel · `[ ]` à faire.
Chaque tâche vise une taille de 0,5 à 2 jours. Les phases suivent la roadmap du README.

## Décisions techniques (prises en autonomie, révisables)

| Sujet | Choix | Pourquoi |
|---|---|---|
| App mobile | **Flutter** (Dart) | Un seul code Android/iOS, SDK déjà installé, bon support MapLibre |
| Rendu carte | **maplibre_gl** + style **OpenFreeMap** (Liberty) | Open source, gratuit, sans clé, données OSM ; auto-hébergeable plus tard |
| Routage | **Valhalla** | Le plus complet (voiture, moto, camion, offline, alternatives, consignes FR) |
| Géocodage | **Photon** | Recherche tolérante (frappe en cours), français, biais de position, auto-hébergeable |
| Voix | `flutter_tts` (TTS de l'appareil) | Aucun coût, hors ligne |
| GPS | `geolocator` | Flux 1 Hz, service au premier plan pendant la navigation |
| État | `ChangeNotifier` simple | Suffisant à ce stade ; migration Riverpod si l'app grossit |
| Stockage local | `shared_preferences` | Réglages + récents, uniquement sur l'appareil |
| Logique de navigation | **Pur Dart, testée** (`lib/navigation/`) | Fiabilité d'abord : testable sans téléphone |
| Serveurs | Instances publiques en dev, **auto-hébergement** (`server/`) avant beta publique | Les instances publiques ont des limites d'usage |
| Région pilote | **France / Île-de-France** | Données ouvertes riches, utilisateur francophone |
| Backend convoi | **Dart** (`dart:io` seul, WebSocket), salles en mémoire, `server/convoy` | Même langage que l'app, aucune dépendance, aucune persistance des positions |

## Phase 0 — Cadrage

- [x] Choix des technos (ci-dessus)
- [x] Projet Flutter Android + iOS, identifiant `app.plumegps`
- [x] Dépôt Git local initialisé
- [ ] Créer le dépôt distant (GitHub/GitLab) et pousser
- [~] CI : `flutter analyze` + `flutter test` + build APK à chaque push — `.github/workflows/ci.yml` prêt, actif dès le push sur GitHub
- [x] Carte affichée sur un téléphone
- [ ] Choisir une licence (suggestion : GPL-3.0 ou MPL-2.0 pour l'app, à trancher)
- [x] Serveur de test : `server/docker-compose.yml` (Valhalla + Photon, région pilote)
- [ ] Déployer ce compose sur le NAS (derrière Tailscale / Cloudflare Tunnel)

## Interface

- [x] Refonte visuelle aux couleurs Plume (thème clair/sombre, bandeau de guidage, cartes d'itinéraire)
- [x] Raccourcis Maison / Travail + récents sur l'accueil
- [x] Confirmation avant d'arrêter le guidage
- [x] Tests d'affichage sur petit écran (débordements)

## Phase 1 — Cœur (MVP « un vrai trajet avec l'app »)

- [x] Affichage carte MapLibre + attribution OSM
- [x] Permission et position GPS (point bleu, recentrage)
- [x] Recherche d'adresse (Photon, biais autour de l'utilisateur, anti-rebond)
- [x] Récents stockés localement + bouton effacer
- [x] Appui long sur la carte → destination (géocodage inverse)
- [x] Calcul d'itinéraire Valhalla, consignes en français
- [x] Affichage de l'itinéraire + destination, cadrage automatique
- [x] Comparaison 2-3 itinéraires (Rapide / Calme / Alternative) avec durée, distance, nb de manœuvres, péages
- [x] ETA honnête en fourchette avant le départ ; pendant le trajet, heure d'arrivée unique mise à jour en direct selon l'allure réelle (+/− min vs départ)
- [x] Moteur de navigation : recalage sur la route, progression, distance à la prochaine manœuvre
- [x] Guidage vocal (alerte anticipée + consigne au moment de tourner), une seule fois par manœuvre
- [x] Détection hors-itinéraire (3 positions consécutives) + recalcul avec cap (pas de demi-tour absurde)
- [x] Caméra de navigation (inclinée, orientée, zoom selon la vitesse), désactivée si l'utilisateur touche la carte
- [x] Écran allumé pendant la navigation, notification de service au premier plan
- [x] Mode simulation (rejouer un trajet sans conduire)
- [x] Réglages : véhicule, péages, autoroutes, ferries, « rester sur les grands axes », verbosité vocale
- [x] Tests unitaires : géo, polyline, parsing Valhalla/Photon, moteur de navigation
- [x] Numéro de sortie de rond-point affiché sur l'icône de manœuvre
- [x] Limite de vitesse affichée + vitesse actuelle (rouge si > limite + 5) — Valhalla `trace_attributes` par tranches de 50 km, panneau masqué si inconnue
- [x] Guidage de voie (flèches, voies à prendre en blanc) + panneaux de sortie (« 12 · Versailles »)
- [x] Effacer la partie déjà parcourue du tracé
- [x] Icône adaptative (vectorielle) et écran de démarrage, y compris Android 12+ — à remplacer par un vrai logo plus tard
- [ ] Tester sur un vrai trajet (domicile → travail) et noter les bugs

## Phase 2 — Fiabilité

- [x] Perte de signal GPS (tunnels) : position estimée le long de la route + bandeau
- [x] Positions GPS très imprécises (>150 m) ignorées
- [x] Carte sombre automatique (nuit 20 h–7 h ou téléphone en mode sombre), réglage Auto / Clair / Sombre
- [ ] Tests sur route : tunnels, échangeurs, ronds-points, centre-ville dense
- [x] Recalcul hors connexion : ancienne route gardée, bandeau + annonce vocale, nouvel essai automatique (bug corrigé : le recalcul n'était jamais retenté)
- [x] Carte hors ligne du trajet (tuiles le long de l'itinéraire, option, ancien trajet supprimé) — zone pilote entière à faire
- [x] Alerte vocale de survitesse (tolérance, une fois par limite), désactivable
- [ ] Mesure de la batterie sur 1 h de navigation, optimisation (fréquence GPS, rafraîchissement caméra)
- [x] Journal du dernier trajet (sans coordonnées), consultable et copiable depuis les réglages
- [x] Rapports de crash respectueux de la vie privée : erreurs gardées sur le téléphone, sans position, à copier (Réglages > Erreurs) — Sentry/GlitchTip auto-hébergé plus tard si besoin
- [ ] Beta fermée 5-10 amis (Firebase App Distribution ou Play Console tests internes)
- [~] Tests widget des écrans (réglages par véhicule, aperçu, convoi, recharge, erreurs) — test d'intégration sur appareil à faire

## Phase 3 — Différenciation

### Mode convoi
- [x] Backend : salle de convoi (WebSocket), positions éphémères en mémoire, aucune persistance, limites de débit
- [x] Code d'invitation à 6 caractères, expire en 12 h, sans compte, lien cliquable (page `/j/CODE` du serveur → `plumegps://join`)
- [x] Carte : véhicules du groupe (couleur chacun), écart en distance et en temps le long de l'itinéraire
- [x] Alerte de séparation (> 5 min ou autre route), une fois par véhicule, bandeau + voix
- [x] Destination commune choisie par l'organisateur, proposée aux autres (« Y aller »)
- [x] Point de rendez-vous intelligent : vrais lieux (parking, aire, café) au milieu du groupe, classés pour que le trajet le plus long soit le plus court (matrice Valhalla)
- [x] Indicateur visible de partage, quitter en un geste, arrêt automatique à l'arrivée, reconnexion auto
- [x] Option « masquer mon dernier kilomètre » (activée par défaut)

### Itinéraires
- [x] Itinéraire calme (pénalité de manœuvre, évite rues résidentielles/service)
- [ ] Calibrer l'itinéraire calme sur des trajets réels (compter ronds-points, changements de voie)
- [x] Itinéraire « Balade » (sans autoroute ni péage, petites routes), toujours proposé à moto, option pour la voiture
- [x] Profils véhicule de base (voiture, moto, camping-car, utilitaire)
- [x] Gabarit personnalisé camping-car / utilitaire (hauteur, largeur, longueur, poids), remorque / caravane (+5 m, 90 km/h, moins de petites rues)
- [x] Profils électrique (autonomie, recharges conseillées), vélo, à pied (option fauteuil roulant : sans marches, pentes douces)
- [ ] Répartir les conducteurs entre alternatives (nécessite backend + trafic)

### Vie privée
- [x] Aucune collecte hors navigation, aucun traceur, réglages sur l'appareil
- [x] Écran « Mes données » (stocké / envoyé, tout effacer)
- [x] Position arrondie à 100 m dans les recherches envoyées aux serveurs tiers (adresses, carburant, aires, signalements) — le calcul d'itinéraire garde la position exacte

## Phase 4 — Lancement

- [ ] Serveur loué UE (Hetzner/OVH/Scaleway) : Valhalla + Photon + tuiles (Planetiler/OpenFreeMap self-host)
- [ ] HTTPS, limitation de débit, clés côté serveur uniquement
- [ ] CGU, politique de confidentialité (RGPD), mentions sur les avertisseurs de zones de contrôle (avis juridique)
- [x] Zones de danger (liste officielle des radars fixes, ministère de l'Intérieur, déc. 2025, mise à jour auto chaque semaine) : zone de 300 m / 2 km / 4 km, contrôle placé au hasard dans la zone, jamais le mot « radar » ni le type — à faire valider par un juriste avant publication
- [ ] Plan de réponse aux fuites de données (CNIL 72 h)
- [x] Signature de release Android configurée (`android/key.properties`, voir docs/RELEASE.md) — keystore à créer
- [ ] Fiche Play Store, captures, publication progressive (staged rollout)
- [~] Version iOS : permissions Info.plist, mode arrière-plan, schéma `plumegps://` faits — CocoaPods, compilation et TestFlight à faire

## Phase 5 — Trafic et revenus

- [x] Ingestion données ouvertes Bison Futé (DATEX II, réseau national) → événements routiers, filtrés sur le téléphone
- [x] Route fermée signalée devant : recalcul automatique qui l'évite (1 h)
- [x] Incidents / travaux / fermetures officiels sur la carte et annoncés en route (« · Bison Futé »)
- [~] Trafic dans le routage, sans utilisateurs :
  - [x] Vitesses mesurées en direct (Bison Futé QTV, ~700 capteurs du réseau national, toutes les 6 min ; fichier national filtré sur le téléphone) → retard par tronçon, bouchons proches fusionnés, confiance réduite au-delà de 30 min de route
  - [x] Ralentissements habituels appris sur le téléphone (morceaux de 500 m, par sens, type de jour et heure ; 2 trajets minimum ; effaçables avec les habitudes)
  - [x] Durées et arrivées des itinéraires avec trafic, « Rapide » = le plus rapide avec trafic, itinéraire « Sans bouchon » quand il fait gagner 2 min
  - [x] En route : recalcul toutes les 2 min avec trafic (contournement du bouchon), arrivée estimée avec le retard restant, annonce vocale à ~2 km, ralentissements en couleur sur la carte
  - [ ] Île-de-France : pas de flux ouvert en direct (DIRIF/Sytadin), seulement les habitudes ; flux Paris (comptages) en retard d'un jour
  - [ ] Bouchons des événements Bison Futé (AbnormalTraffic avec début/fin) comme ralentissements
  - [ ] Vrai trafic dans le graphe Valhalla (serveur auto-hébergé, `traffic.tar`) quand il y aura des utilisateurs
- [x] Heure de départ conseillée, d'après mes propres trajets passés (le serveur Valhalla public n'a pas de données trafic)
- [ ] Premium simple (abonnement Play Billing / StoreKit), essai sans carte bancaire
- [ ] Suivi des abonnements (RevenueCat ou serveur maison)

## Phase 6 — Multi-étapes et multimodal

- [x] Multi-étapes : jusqu'à 3 étapes dans l'ordre choisi, annonces « votre étape », étapes passées retirées, conservées au recalcul
- [x] Ordre optimal des étapes (bouton « Optimiser l'ordre », sinon l'ordre choisi est gardé)
- [ ] OpenTripPlanner avec GTFS Île-de-France (IDFM) + GBFS (Vélib')
- [ ] Trajets combinés voiture + train (P+R), vélo + TC
- [ ] Guidage mode par mode

## Phase 7 — Plus tard

- [ ] Android Auto / CarPlay
- [x] Prix des carburants (open data officiel) : autour de moi ou sur ma route (détour), ajout en étape en un geste
- [x] Prix estimé (≈) quand la station ne publie pas : médiane des voisines du même type (autoroute/route), sinon moyenne du département ; stations en rupture exclues
- [ ] Enseigne des stations (OSM `brand` via Overpass auto-hébergé — l'instance publique est saturée)
- [x] Prix communautaires (« J'ai payé ») : médiane des conducteurs sur 3 jours, prioritaire quand plus récent que le prix officiel
- [x] Recharge VE : bornes IRVE autour de moi / sur ma route, filtre de puissance, recharges conseillées selon l'autonomie — disponibilité temps réel à faire
- [~] Signalements communautaires : 6 types, expiration, confirmation/infirmation, pas d'auto-confirmation, limites de débit, annonce vocale, « toujours là ? » — reste : persistance serveur (score de fiabilité par contributeur : fait)
- [x] Partage de l'heure d'arrivée (SMS, WhatsApp…), sans position ni lien de suivi
- [x] Pauses intelligentes : rappel toutes les 2 h, pause repas, aires sur la route ajoutables en étape
- [x] Apprentissage des habitudes sur l'appareil : trajet habituel proposé, réglage suggéré (péages, autoroute) après des choix répétés
- [x] Assistant en langage naturel local (« Lyon sans péage avec une pause ») : règles en français, rien n'est envoyé
- [x] Positions partagées par d'autres apps (`geo:`, liens de carte, coordonnées collées)
- [ ] Offline complet (tuiles + routage sur l'appareil, ex. Valhalla mobile)
- [ ] B2B flottes, API
