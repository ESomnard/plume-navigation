# Publier une version signée (Android)

## Télécharger la dernière version (automatique)

À chaque push sur `main`, GitHub Actions (`.github/workflows/apk.yml`) lance les tests, construit l'APK signé et le
publie dans les Releases. Sur le téléphone, connecté à GitHub (dépôt privé), ouvrir :

https://github.com/ESomnard/plume-navigation/releases/latest/download/plume-navigation.apk

Secrets nécessaires dans le dépôt : `ANDROID_KEYSTORE_BASE64` (la clé `.jks` en base64) et `ANDROID_KEYSTORE_PASSWORD`.
Toujours la même clé : sinon Android refuse d'installer la mise à jour par-dessus.

## À la main

1. Créer la clé (une seule fois, à sauvegarder hors du dépôt) :

   ```sh
   keytool -genkey -v -keystore ~/plume-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias plume
   ```

2. Créer `android/key.properties` (ignoré par Git) :

   ```properties
   storeFile=/Users/<vous>/plume-release.jks
   storePassword=…
   keyAlias=plume
   keyPassword=…
   ```

3. Construire : `flutter build appbundle --release` (Play Store) ou `flutter build apk --release`.
   Sans `key.properties`, la version release est signée avec la clé de debug (installable, pas publiable).

4. Avant le Play Store : remplacer l'identifiant `app.plumegps.plume_gps` si besoin (il ne pourra plus changer),
   mettre les serveurs auto-hébergés en HTTPS (`--dart-define=PLUME_VALHALLA_URL=…`), rédiger CGU et politique de
   confidentialité, publier d'abord en test interne puis en déploiement progressif.

## iOS

`Info.plist` contient les textes de permission de localisation, le mode arrière-plan (guidage écran verrouillé) et le
schéma `plumegps://` des invitations. Reste à faire sur un Mac avec Xcode : `sudo gem install cocoapods`,
`cd ios && pod install`, réglage de l'équipe de signature, puis `flutter build ipa` et TestFlight.
