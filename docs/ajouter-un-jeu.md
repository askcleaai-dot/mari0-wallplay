# Ajouter un jeu au catalogue WallPlay en ligne

Un développeur dépose son jeu avec **son propre compte** et y joue dans le navigateur. Le code source de mappingprojo n’est pas nécessaire : le site vérifie le zip avec le protocole WallPlay (version 1, schémas de `@wallplay/protocol`) et lance la partie tout seul.

Le dossier [exemple-en-ligne](../exemple-en-ligne) est un jeu complet qui passe ces contrôles. Copiez-le, changez l’`id`, et déposez-le. Le fichier `wallplay.js` tient la conversation avec la plateforme ; il reprend le client du SDK (`sdk/client-ts`) sans en dépendre.

Ouvrez le site WallPlay, page **Déposer un jeu** (`/#/deposer`). L’adresse est celle de Réglages › Boutique dans l’application, ou la variable `WALLPLAY_STORE_URL`.

## Ce que le site publie

Une archive d’un **jeu web** : HTML, JavaScript, WebAssembly, images et sons. Le manifeste dit comment le lancer :

```json
"runtime": { "mode": "web", "entry": "index.html" }
```

`index.html` est la page qui démarre le jeu. Tous les chemins sont relatifs à cette page : le jeu est servi depuis son propre dossier, dans un cadre isolé. Il charge ses fichiers, il joue du son, et il parle à WallPlay. Il n’ouvre pas Internet, `localStorage`, ni une autre fenêtre. Emballez donc images, sons et polices dans le zip.

Limites du dépôt : **100 Mo** pour le zip, **300 Mo** une fois décompressé, **5 000** fichiers. Pas de lien symbolique, pas de chemin absolu (`C:\…`, `/…`), pas de `..`.

Le site refuse les programmes (`.exe`, `.dll`, `.bat`, `.ps1`, `.sh`, `.jar`, …) et tout manifeste dont `runtime.mode` vaut `native-capture`. Un jeu comme Mari0 (LÖVE, fenêtre capturée) s’installe dans **l’application** WallPlay : catalogue › **Installer depuis un dossier…** ou **Installer depuis un .zip…**. Le guide ci-dessous concerne le site.

## 1. Préparer le dossier

Le dossier installé a cette forme. `game.json` est à la racine.

```
mon-jeu/
  game.json
  world.json
  cover.svg
  index.html
  assets/…
```

`id` et `version` du manifeste sont **les mêmes** que ceux envoyés par le code au moment du `hello`. `id` : 2 à 63 caractères parmi `a-z`, `0-9` et `-`, en commençant par une lettre ou un chiffre. Il ne change plus ensuite : les mondes des joueurs y sont rattachés. `version` suit `1.2.3` et augmente à chaque mise à jour.

Exemple minimal, à adapter :

```json
{
  "format": "wallplay.game",
  "protocol": 1,
  "id": "mon-jeu",
  "name": "Mon jeu",
  "version": "0.1.0",
  "description": "Une phrase : ce qu’on fait sur le mur, et comment on gagne.",
  "authors": ["Votre nom"],
  "license": "MIT",
  "cover": "cover.svg",
  "runtime": { "mode": "web", "entry": "index.html" },
  "players": { "min": 1, "max": 4 },
  "roles": {
    "playable": {
      "min": 1,
      "max": 1,
      "label": "Terrain",
      "description": "Là où l’on joue.",
      "examples": ["le pan de mur entier", "le mur au-dessus d’un canapé"]
    },
    "goal": {
      "min": 1,
      "label": "Arrivée",
      "description": "Le but de la partie.",
      "examples": ["un cadre", "une horloge"]
    },
    "obstacle": {
      "description": "Un solide.",
      "examples": ["une étagère", "un rebord de fenêtre"]
    },
    "spawn": { "label": "Départ", "description": "Les joueurs partent d’ici." },
    "forbidden": {
      "description": "Jamais éclairée, et infranchissable.",
      "examples": ["une fenêtre", "un miroir", "une télévision"]
    }
  },
  "controls": { "move": "Se déplacer", "jump": "Sauter" },
  "world": "world.json"
}
```

Champs qui font échouer le dépôt s’ils manquent ou s’ils sont faux :

| Champ | Règle |
|---|---|
| `format` | `"wallplay.game"` |
| `protocol` | `1` |
| `runtime.mode` | `"web"` |
| `runtime.entry` | Un fichier `.html` présent dans l’archive |
| `world` | Obligatoire en ligne. Le fichier doit exister. |
| `cover` | Facultatif. S’il est indiqué, le fichier existe et c’est un PNG, JPEG, WebP, GIF ou SVG. Affichage 320×140, prévoir par exemple 640×280. |
| `roles.playable` | Obligatoire, `min` au moins 1 |
| `players` | Entre 1 et 16 |

`name` : 60 caractères au plus. `description` : 500 au plus. Mettez un `label`, une `description` et des `examples` d’objets réels sur chaque rôle : l’assistant de mapping les lit à voix haute au joueur. Seuls les rôles vraiment indispensables ont un `min`.

Les rôles utiles : `playable`, `obstacle`, `platform`, `climbable`, `bounce`, `hazard`, `decor`, `spawn`, `goal`, `trigger`, `hud`, `portal`, `forbidden`. Déclarez seulement ceux que le jeu comprend.

Étiquettes propres (comme `mari0:brick` dans ce dépôt) : un `tagPrefix` égal à l’`id`, et une liste `tags` dont chaque `id` commence par ce préfixe. Elles s’appliquent à un rôle (`appliesTo`).

## 2. Fournir un monde d’exemple complet

`world.json` est le niveau de départ. Le joueur le cale sur son mur. **Jouer** reste indisponible tant qu’une exigence du manifeste manque, et le site refuse le zip si ce monde est incomplet.

```json
{
  "format": "wallplay.world-template",
  "description": "Ce qu’on va caler sur le mur, en une phrase.",
  "shapes": [
    {
      "id": "level",
      "name": "Terrain",
      "role": "playable",
      "kind": "quad",
      "points": [
        { "x": 0.06, "y": 0.08 },
        { "x": 0.94, "y": 0.08 },
        { "x": 0.94, "y": 0.92 },
        { "x": 0.06, "y": 0.92 }
      ],
      "hint": "Le pan de mur où l’on joue. Calez les 4 coins sur le mur libre."
    },
    {
      "id": "start",
      "name": "Départ",
      "role": "spawn",
      "kind": "quad",
      "points": [
        { "x": 0.1, "y": 0.72 },
        { "x": 0.18, "y": 0.72 },
        { "x": 0.18, "y": 0.88 },
        { "x": 0.1, "y": 0.88 }
      ],
      "hint": "Les joueurs partent d’ici."
    },
    {
      "id": "finish",
      "name": "Arrivée",
      "role": "goal",
      "kind": "quad",
      "points": [
        { "x": 0.78, "y": 0.18 },
        { "x": 0.9, "y": 0.18 },
        { "x": 0.9, "y": 0.36 },
        { "x": 0.78, "y": 0.36 }
      ],
      "hint": "Posez-la sur un cadre ou une horloge, à portée de saut."
    }
  ]
}
```

Les coordonnées vont de 0 à 1 sur l’image du projecteur (origine en haut à gauche). Chaque forme a un `hint`. Chaque forme autre que `playable` est **à l’intérieur** d’une zone jouable : une forme dehors est ignorée, et le dépôt est refusé. Respectez chaque `min` et chaque `max` de `roles`. Le site reconstruit le niveau en 1920×1080 pour le vérifier.

Mari0 montre un monde plus riche : `mari0-wallplay/world.json` (plateformes, étiquettes, ennemis, arrivée).

## 3. Parler à WallPlay

`exemple-en-ligne/wallplay.js` le fait déjà. `gameId` et `gameVersion` dans `new WallPlayClient({ … })` sont ceux de `game.json`.

WallPlay ouvre la page avec `#wallplay=<url>&token=<jeton>&protocol=1`. En ligne, l’adresse WebSocket est `ws://127.0.0.1:9/wallplay-bridge` : elle ne sort pas du navigateur, un script injecté par le site la transforme en messages vers la page. Le jeu ouvre simplement `new WebSocket` sur l’adresse lue dans le fragment. Sur l’application de bureau, la même adresse est une vraie WebSocket locale. Le même zip fonctionne des deux côtés.

Le jeu dessine à `output.width` × `output.height`, sur fond **noir**. Sur le mur, le noir est transparent. Le jeu dessine son monde. WallPlay dessine le décor et garde les zones `forbidden` noires. Le jeu traite quand même ces zones comme des obstacles.

WallPlay lance la page et ajoute dans l’adresse `#wallplay=<url>&token=<jeton>`. Le jeu ouvre cette WebSocket et envoie des objets JSON, un par message texte.

```json
{ "type": "hello", "protocol": 1, "token": "<le jeton>", "gameId": "mon-jeu", "gameVersion": "0.1.0" }
```

Puis, dans l’ordre :

| Qui | Message | Le jeu |
|---|---|---|
| WallPlay | `welcome` | Connexion acceptée |
| WallPlay | `level` | Construire le monde à partir de `level.shapes` et de `level.output`, puis envoyer `ready` en moins de 30 secondes |
| Jeu | `ready` | WallPlay envoie `start` |
| WallPlay | `start` | La partie commence |
| WallPlay | `input` | État **complet** des commandes d’un joueur. Garder le dernier reçu par joueur. |
| Jeu | `state` | Facultatif. Scores en cours, à chaque changement. |
| Jeu | `end` | Une seule fois. Scores et gagnant. WallPlay affiche l’écran de fin. |
| WallPlay | `pause` / `resume` | Figer le jeu, puis le reprendre |
| WallPlay | `stop` | Répondre `end` si la partie avait commencé, puis `bye`, et s’arrêter |
| Jeu | `bye` | Au revoir |

`hello` part dans les **10 secondes** après le lancement. `gameId` et `gameVersion` sont ceux de `game.json`.

Un `input` ressemble à ceci. `player` est l’index WallPlay (0, 1, 2…), le même que `level.players[i].index`.

```json
{
  "type": "input",
  "player": 0,
  "axes": { "moveX": 1, "moveY": 0, "aimX": 0, "aimY": 0 },
  "buttons": { "jump": false, "fire": false, "action": false, "alt": false },
  "pointer": null
}
```

Les axes vont de -1 à 1. Décrivez dans `controls` uniquement les actions que le jeu utilise : `move`, `aim`, `jump`, `fire`, `action`, `alt`.

Fin de partie :

```json
{
  "type": "end",
  "scores": [
    { "player": 0, "score": 1 },
    { "player": 1, "score": 0 }
  ],
  "winner": 0
}
```

`winner` vaut `null` en cas d’égalité ou d’arrêt sans vainqueur.

```html
<script src="wallplay.js"></script>
<script>
  const client = new WallPlayClient({ gameId: 'mon-jeu', gameVersion: '0.1.0' });
  client.on('level', (level) => {
    canvas.width = level.output.width;
    canvas.height = level.output.height;
    monde = construire(level); // level.shapes, role 'playable', 'obstacle', 'goal'…
    client.ready();
  });
  client.on('stop', () => {
    if (client.started) client.end(scores, gagnant);
    client.bye();
  });
  client.connect();
  // dans la boucle : client.inputOf(indexDuJoueur)
  // à la victoire : client.end(scores, indexDuGagnant) une seule fois
</script>
```

Les boutons `fire2` et `action2` sont facultatifs : une plateforme plus ancienne ne les envoie pas. `wallplay.js` les rend toujours vrai ou faux. Les clés autorisées dans `controls` sont `move`, `moveX`, `moveY`, `aim`, `jump`, `fire`, `fire2`, `action`, `action2`, `alt`. Chaque texte fait 80 caractères au plus.

Un quadrilatère (`"kind": "quad"`) a exactement 4 points. `homepage`, s’il est présent, est une URL `http` ou `https`. Un message de type inconnu s’ignore : les versions suivantes en ajouteront.

Le niveau est figé pour la partie. Coordonnées : pixels de l’image projetée, origine en haut à gauche. Une forme peut arriver en plusieurs polygones. `level.players` donne `index`, `name` et `color` (`#rrggbb`). `level.realWidthMeters` est la largeur réelle du mur si le joueur l’a mesurée, sinon `null` : dans ce cas, taillez les personnages en proportion de la zone jouable.

Mari0 fait la même conversation en Lua, sans le client TypeScript : `mari0/wallplay/client.lua`.

## 4. Zipper

`game.json` est à la **racine** du zip, ou dans **un seul** dossier au premier niveau. Les deux formes sont acceptées :

```
game.json
world.json
index.html
```

```
mon-jeu/game.json
mon-jeu/world.json
mon-jeu/index.html
```

Sous PowerShell, pour mettre les fichiers à la racine :

```powershell
Compress-Archive -Path .\mon-jeu\* -DestinationPath .\mon-jeu.zip
```

Vérifiez l’archive avant l’envoi : ouvrez-la, `game.json` se voit tout de suite, `index.html` est bien celui de `runtime.entry`, et aucun `.exe` ni script ne s’y trouve. Le script `build.ps1` de ce dépôt sert à l’application Windows ; il ne va pas dans un zip destiné au site.

## 5. Déposer

1. Sur le site, créez un compte : e-mail, mot de passe d’au moins 10 caractères, nom affiché (2 à 40 caractères). Ce compte dépose, met à jour et retire ses jeux. Il ne donne pas accès au code de la plateforme.
2. Ouvrez **Déposer un jeu**.
3. Glissez le `.zip`, ou cliquez pour le choisir.
4. **Vérifier et publier**.

Le site répond soit par la fiche du jeu (« est en ligne »), soit par la raison du refus et une liste de détails (champ du manifeste, forme hors du terrain, minimum de rôles manquant). Corrigez, reconstruisez le zip, renvoyez-le.

La fiche donne deux liens : la page du jeu, et **Le tester** (`/jouer.html?jeu=<id>`). Créez un monde, jouez la partie, arrêtez-la. Le même compte met à jour ou retire le jeu depuis **Mes jeux**.

Pour une nouvelle version : augmentez `version` dans `game.json` **et** dans le `hello` (ou `gameVersion` du client). Gardez le même `id`. Renvoyez le zip depuis **Déposer**.

## Refus fréquents

| Message | Correction |
|---|---|
| Aucun `game.json` à la racine | Le zip contient un dossier de trop. Zippez le contenu du dossier du jeu, ou un seul dossier. |
| `runtime.mode` natif, ou fichier programme refusé | Jeu web uniquement. Retirez `.exe`, `.dll`, scripts. |
| Page d’entrée introuvable | `runtime.entry` pointe vers un `.html` qui est dans le zip. |
| Monde d’exemple incomplet | Chaque `min` / `max` de `roles` est respecté. |
| Forme hors de toute zone jouable | Déplacez la forme à l’intérieur du `playable` dans `world.json`. |
| `game.json` ne respecte pas le format | Le détail cite le champ. `format`, `protocol`, `id` et `version` sont les premiers à relire. |
| Archive trop grosse | Sous 100 Mo, et sous 300 Mo décompressés. |

## Avant d’envoyer

- `id` et `version` identiques dans le manifeste et dans le code.
- Description en une ou deux phrases, jaquette présente.
- Monde d’exemple jouable tel quel, chaque forme avec un `hint`, tout est dans le terrain.
- Le jeu dessine à la taille de `output`, sur fond noir.
- Il lit les commandes WallPlay, il se fige pendant `pause`.
- `end` une seule fois ; `stop` reçoit `end` puis `bye`.
- `hello` en moins de 10 secondes, `ready` en moins de 30 secondes.
- Partie essayée sur le site, avec le monde d’exemple et avec un monde modifié.
