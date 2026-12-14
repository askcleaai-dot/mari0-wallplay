# Mari0 sur WallPlay

Mari0 est le jeu de Maurice Guégan et [Stabyourself.net](https://github.com/Stabyourself/mari0) : une plateforme dans l’esprit de Super Mario, avec le pistolet à portails de Portal. Ce dépôt en est l’adaptation pour [WallPlay](docs/ajouter-un-jeu.md) : le mur éclairé par le projecteur **devient le niveau**.

Licence MIT. Le jeu d’origine tourne avec [LÖVE 11.5](https://love2d.org/).

## Ce que fait l’adaptation

WallPlay trace des formes sur le mur (étagère, cadre, fenêtre) et leur donne un rôle. Au lancement, il envoie ce niveau au jeu. Mari0 le transforme en carte de tuiles, puis joue comme d’habitude : physique, ennemis, blocs, portails. Le clavier et la souris du jeu sont remplacés par les commandes de WallPlay.

Le raccord tient dans `mari0/wallplay/client.lua`, branché depuis `mari0/main.lua` seulement quand la variable `WALLPLAY_URL` est présente. Sans WallPlay, Mari0 reste le jeu d’origine.

### Le mur devient une carte

La hauteur visible de Mari0 fait 224 pixels (15 rangées de tuiles, la première et la dernière à moitié hors cadre). L’image du projecteur est ramenée à cette hauteur : une tuile couvre donc la même part du mur quelle que soit la résolution.

| Forme sur le mur | Rôle WallPlay | Dans Mari0 |
|---|---|---|
| Pan de mur libre | `playable` | Air. Le bas du pan sert de sol. Hors de la forme, c’est un mur. |
| Étagère, rebord, meuble | `obstacle` | Rangée de blocs. Une étagère plus fine qu’une tuile reste une tuile dans chaque colonne qu’elle traverse. |
| Même forme, étiquette « Briques » | `obstacle` + `mari0:brick` | Briques cassables d’un coup de tête |
| Même forme, étiquette « Blocs ? » | `obstacle` + `mari0:question` | Blocs « ? ». Celui du milieu cache un champignon. |
| Départ | `spawn` | Position des joueurs (1 à 4) |
| Départ, étiquette « Goomba » ou « Koopa » | `spawn` + `mari0:goomba` / `mari0:koopa` | Un ennemi à la place d’un joueur |
| Cadre, horloge | `goal` | Étoile dorée. Le premier joueur qui la touche gagne. |
| Fenêtre, miroir, télévision | `forbidden` | Reste noir, et bloque comme un mur |

Le monde livré (`mari0-wallplay/world.json`) est déjà jouable : un niveau, trois plateformes, une rangée de blocs « ? », un Goomba, un Koopa et une arrivée en haut à droite. Dans WallPlay, on cale ces formes sur les vrais objets du mur.

### Commandes

WallPlay envoie des actions, pas des touches. Mari0 les traduit ainsi.

| Action WallPlay | Dans Mari0 |
|---|---|
| `move` | Marcher, s’accroupir (bas), utiliser (haut). Au clavier, vise aussi. |
| `aim` | Viser le pistolet à portails (stick droit). Sans visée, le jeu vise dans la direction de la marche. |
| `jump` | Sauter |
| `fire` | Courir (maintenir) ; boule de feu avec la fleur |
| `action` | Portail bleu |
| `alt` | Portail orange |

### Déroulé d’une partie

1. Mari0 se connecte en WebSocket et envoie `hello` (`gameId` : `mari0`, `version` : `0.1.0`).
2. Il reçoit `level`, construit la carte, répond `ready`.
3. Sur `start`, la course commence. Les vies sont infinies, le compte à rebours est coupé.
4. Le premier joueur dans l’arrivée envoie `end` (score 1 pour lui, 0 pour les autres). WallPlay affiche l’écran de fin.
5. Sur `stop`, le jeu envoie `end` s’il ne l’a pas déjà fait, puis `bye`, et se ferme.

La fenêtre s’appelle « Mari0 », sans bordure, à la taille exacte de l’image projetée. Le fond est noir : sur le mur, le noir n’éclaire rien. L’arrivée est dessinée par-dessus, en doré.

## Jouer dans WallPlay

Ce dépôt **est** le jeu. Il n’est pas compilé dans la console WallPlay, et il n’est pas un titre de la boutique. La boutique ne garde un jeu téléchargé que le temps d’une session, et elle refuse les programmes. Mari0 s’installe dans **la bibliothèque de la personne**, sur le WallPlay qu’elle a devant elle. Une autre personne avec le même zip fait la même installation chez elle : rien n’est enregistré sur une console en particulier.

1. Télécharger [mari0-wallplay.zip](https://github.com/askcleaai-dot/mari0-wallplay/releases/latest) (le jeu entier : code, images, sons, et LÖVE 11.5 dans `bin\`).
2. Ouvrir WallPlay, **Bibliothèque**, **Installer un .zip…**, choisir cette archive.
3. Accepter l’avertissement : c’est un programme Windows, WallPlay le lance et capture sa fenêtre.
4. Ouvrir Mari0, **Nouveau monde**, caler les formes sur le mur, **Jouer**.

WallPlay copie le jeu dans `%APPDATA%\WallPlay\games\mari0`. Cette copie reste après un redémarrage. **Désinstaller**, sur la page du jeu, l’enlève. Le dossier de la console et la boutique ne sont pas modifiés.

Pour reconstruire l’archive soi-même (LÖVE 11.5 installé, `winget install Love2d.Love2d --version 11.5`) :

```powershell
cd mari0-wallplay
.\build.ps1 -Zip
```

L’archive produite est `mari0-wallplay\dist\mari0-wallplay.zip`.

Le dossier [exemple-en-ligne](exemple-en-ligne) est un autre jeu, en page web, pour le site. Le guide est dans [docs/ajouter-un-jeu.md](docs/ajouter-un-jeu.md). Mari0 ne passe pas par ce site.

## Dossier

```
mari0/                    jeu LÖVE et module wallplay/
mari0-wallplay/game.json  manifeste lu par WallPlay
mari0-wallplay/world.json monde d'exemple
mari0-wallplay/build.ps1  assemble dist\mari0
exemple-en-ligne/         jeu web prêt à déposer (compte en ligne, sans mappingprojo)
docs/ajouter-un-jeu.md    déposer un jeu web sur WallPlay en ligne
```
