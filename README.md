# T-ranslate

App de barre des menus qui capture une zone de l'écran et l'affiche traduite, avec la même mise en page.
Tout se passe sur le Mac : aucune capture n'est envoyée en ligne. macOS 15 ou plus récent.

## Installation

1. Télécharger `T-ranslate.zip` depuis la [dernière version](https://github.com/Moyaxzan/T-Ranslate/releases/latest), l'ouvrir et glisser l'app dans **Applications**.
2. Ouvrir l'app. macOS la bloque car elle n'est pas signée par Apple : aller dans
   **Réglages Système › Confidentialité et sécurité**, puis cliquer sur **Ouvrir quand même**.
3. À la première capture, autoriser l'**enregistrement de l'écran**, puis relancer l'app.
4. À la première traduction, accepter le téléchargement des langues.

## Utilisation

- Raccourci par défaut : **Control + Command + Espace** (⌃⌘Espace), puis tracer une zone. **Échap** annule.
  Il remplace celui des emojis de macOS, qui restent accessibles avec 🌐 + E. Il se change dans **Réglages…**.
- Vérifier les langues (la source est détectée automatiquement), puis **Traduire** (↩). Si une langue source
  fixe est choisie dans les réglages, la traduction part directement.
- **Save** (⌘S) enregistre, **Copier** (⌘C) copie, **Original** compare, le globe change les langues, **Échap** ferme sans rien garder.
- **Zoom** : pincer sur l'image, ⌘ + molette, ⌘+ / ⌘− ou double-clic. ⌘0 revient à 100 %. Glisser déplace l'image zoomée.
- La **taille minimale du texte** (11 pt par défaut) se règle dans **Réglages…**. Elle s'applique quand il y a la place.
- **Update** installe la dernière version.

## Développement

| Commande | Effet |
|---|---|
| `scripts/test.sh` | Tests |
| `scripts/build.sh` | Crée `dist/T-ranslate.app` et le zip |
| `scripts/release.sh "Notes"` | Publie la version du fichier `VERSION` sur GitHub |

Le repo de mise à jour se règle dans `config.sh`. Il doit être public : l'app ne contient aucun jeton d'accès.

Les versions sont signées avec le certificat auto-signé « T-ranslate Signing » du trousseau, à conserver d'une
version à l'autre. Pour construire l'app sans lui : `SIGN_IDENTITY=- scripts/build.sh`.
