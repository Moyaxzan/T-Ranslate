# Repo GitHub public (proprietaire/nom) où l'app cherche ses mises à jour. Vide = bouton Update désactivé.
UPDATE_REPOSITORY="Moyaxzan/T-Ranslate"
BUNDLE_ID="app.t-ranslate.mac"
# Certificat auto-signé du trousseau. Il doit rester le même d'une version à l'autre, sinon macOS
# redemande l'autorisation d'enregistrement de l'écran. "-" = signature locale sans certificat.
SIGN_IDENTITY="${SIGN_IDENTITY:-T-ranslate Signing}"
