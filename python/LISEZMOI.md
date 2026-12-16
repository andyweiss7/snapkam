# ANDY Cam (Python)

Ta caméra, un seul filtre (« fille »), et une caméra virtuelle pour OBS.
Pas de Lens Snap : tout est écrit pour cette appli.

## Installation (une seule fois)

1. Installe **Python 3.12** depuis https://www.python.org/downloads/
   (coche **« Add python.exe to PATH »** dans l'installeur).
2. Installe **OBS Studio** si ce n'est pas déjà fait : il fournit la caméra virtuelle.
3. Double-clique sur **`setup.bat`**. Il prépare tout et télécharge les modèles du visage
   (environ 120 Mo, une seule fois).

## Lancer

Double-clique sur **`run.bat`**.

- `run.bat --list` : liste les caméras.
- `run.bat --camera 1` : prend la 2ᵉ caméra (ta Cam Link si ce n'est pas la première).

## Dans OBS

Ajoute une source **Périphérique de capture vidéo** → **OBS Virtual Camera**.
N'appuie pas sur « Démarrer la caméra virtuelle » dans OBS : c'est ANDY Cam qui l'alimente.

## Commandes

| Touche | Action |
|---|---|
| **F** | Filtre on/off |
| **V** | Caméra virtuelle on/off |
| **C** | Caméra suivante |
| **M** | Miroir |
| **P** | Voir les points du visage |
| **Q** / Échap | Quitter |

Les curseurs **Shape** (forme du visage), **Skin** (peau) et **Makeup** (maquillage)
règlent le filtre en direct. Tout est gardé dans `settings.json`.

### OSC (ta manette)

Port 9010 : `/andycam/filter 0|1`, `/andycam/shape 0..1`, `/andycam/skin 0..1`,
`/andycam/makeup 0..1`.

## Ce que fait le filtre

- **Forme** : mâchoire et menton affinés, yeux agrandis, nez affiné, lèvres plus pulpeuses,
  sourcils remontés.
- **Peau** : lissée, ombre de barbe atténuée, teint plus lumineux.
- **Maquillage** : eye-liner, fard à paupières, blush, rouge à lèvres.

Le visage est suivi par la carte graphique (ONNX Runtime + DirectML sur ta RTX).
La barre en haut de la fenêtre indique si c'est bien la carte (« GPU (DirectML) ») qui travaille.

Limite : les cheveux ne changent pas (cheveux longs = prochaine étape).
