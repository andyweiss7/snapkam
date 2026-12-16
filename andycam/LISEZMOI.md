# ANDY Cam (C++)

La caméra, un filtre visage, et la caméra virtuelle « ANDY Cam » pour OBS.

## Installer / mettre à jour

1. Télécharger le dossier `andycam` (ou tout le dépôt) sur le PC.
2. Double-cliquer **`build.bat`**.
   - La première fois : télécharge ~1 Go (MSYS2 avec le compilateur et Qt, ONNX Runtime DirectML,
     les modèles visage) et compile — 10 à 20 minutes. Les fois suivantes : 1 à 2 minutes.
   - Windows demande une fois l'autorisation administrateur : c'est pour enregistrer la caméra « ANDY Cam ».
3. L'app est installée dans `%LOCALAPPDATA%\Programs\ANDY Cam`, avec un raccourci sur le bureau
   et dans le menu Démarrer (avec « Register camera » et « Uninstall ANDY Cam »).

Si `C:\msys64` existe déjà, il est utilisé ; sinon MSYS2 est mis dans `andycam\tools\`.

## Les filtres

- **Girl** : visage plus fin, peau lissée, maquillage (curseurs Face shape / Skin / Makeup, 5 rouges à lèvres).
- **TEST** : affiche les 106 points du visage et un panneau qui dit **où tourne chaque étape** :
  « Face tracking : NVIDIA GeForce RTX … (DirectML) » en vert = suivi du visage sur la carte NVIDIA.
  En rouge « CPU » = pas sur la carte graphique.
  Le dessin du filtre Girl tourne sur le processeur (multi-cœurs), c'est affiché aussi.
- **No filter** : la caméra telle quelle.

## OSC (port 9010 par défaut, 127.0.0.1)

    /andycam/filter   girl | test | none   (ou 1 | 2 | 0)
    /andycam/shape    0 … 1
    /andycam/skin     0 … 1
    /andycam/makeup   0 … 1
    /andycam/lipstick 0 … 4
    /andycam/mirror   0 | 1
    /andycam/virtual  0 | 1

## Vérifier le suivi du visage sans ouvrir la fenêtre

    "%LOCALAPPDATA%\Programs\ANDY Cam\ANDY Cam.exe" --check none > check.txt

## Désinstaller

Menu Démarrer → ANDY Cam → Uninstall ANDY Cam.

Modèles visage : InsightFace buffalo_s (usage non commercial). Police : Bricolage Grotesque (OFL).
