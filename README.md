# 🎮 Mes projets

Des petits projets simples et utiles par **Victoiry** — un dossier par projet.

## 📁 Organisation du dépôt

| Dossier | Projet |
|---|---|
| `minitodo/` | 📝 **Mini To-Do** — liste de tâches dans le terminal |
| `mots-de-passe/` | 🔐 **Générateur de mots de passe** sécurisés |
| `pomodoro/` | ⏱️ **Minuteur Pomodoro** (25 min / 5 min) |
| `tri-fichiers/` | 🗂️ **Tri-fichiers** — range un dossier par type de fichier |
| `convertisseur/` | 📐 **Convertisseur d'unités** |
| `hachage/` | 🔑 **Hachage** — empreintes de fichiers et textes |
| `calculette/` | 🧮 **Calculette** sécurisée |
| `des/` | 🎲 **Des** — dés, pile ou face, tirages au sort |
| `depenses/` | 💶 **Dépenses** — suivi de dépenses simple |
| `doublons/` | 🔍 **Doublons** — fichiers identiques |
| `poids-dossiers/` | 📏 **Poids-dossiers** — qui bouffe le disque ? |
| `chrono/` | ⏱️ **Chrono** — chronomètre persistant |
| `renomme/` | 🏷️ **Renomme** — renommage de fichiers en masse |
| `dates/` | 📅 **Dates** — calculateur de dates |
| `mots/` | 📝 **Mots** — compteur de mots et caractères |
| `compare/` | 🔎 **Compare** — comparaison de textes |
| `sauvegarde/` | 🗃️ **Sauvegarde** — sauvegardes compressées |
| `encodeur/` | 🔗 **Encodeur** — Base64 & URL |
| `morse/` | 📯 **Morse** — texte ↔ code Morse |
| `garcon-runner/` | 🏃 **Petit Garçon Runner** — jeu arcade (pygame) |
| `shortaction/` | ⌨️ **ShortAction** — raccourcis clavier personnalisés (macOS/Windows, app PySide6) |
| `depotscore/` | 🩺 **DepotScore** — audit de dépôts GitHub : score, utilité, lien de téléchargement |
| `sillage/` | 🌊 **Sillage** — mémorisation par répétition espacée (app web locale, Python) |
| `mail-traducteur/` | ✉️ **MailTrad** — extension native Apple Mail pour macOS : traduction en conservant le HTML, les images et les pièces jointes |

💡 Tous les outils de la boîte à outils marchent avec **Python 3 seul** — aucune dépendance à installer.
Exceptions : `shortaction/` (PySide6), `sillage/` (application web locale) et `mail-traducteur/` (projet Swift/MailKit séparé, macOS 15+).

## 🏷️ Versions et paquets

Chaque programme reste dans son dossier et possède un **fichier de version** nommé
`<NomDuProjet><Version>`, par exemple `calculette/Calculette1.0` ou
`shortaction/ShortAction1.0`.

Le catalogue [`programmes.json`](programmes.json) décrit les 23 programmes et leurs
points d'entrée. Le script `outils/paquets.py` permet de tout tester et de construire
les paquets :

```bash
python outils/paquets.py lister
python outils/paquets.py tester-sources
python outils/paquets.py construire --projet calculette
```

Tous les programmes possèdent une **interface graphique** : formulaires Tkinter
pour les outils et le jeu GarconRunner, tableau de bord pour Sillage,
interface native pour ShortAction et MailTrad. Aucun lanceur terminal n'est nécessaire.
MailTrad possède son propre projet Xcode et son propre workflow macOS ; il n'est pas
inclus dans le catalogue Python des 23 outils. Le workflow produit un **DMG universel**
(`MailTrad-macOS.dmg`, Apple Silicon et Intel) dans l'artefact **MailTrad-macOS-DMG** :
[télécharger le DMG](https://github.com/Victoiry/Projet/releases/download/mailtrad-v1.0.0/MailTrad-macOS.dmg)
ou consulter le [workflow MailTrad](https://github.com/Victoiry/Projet/actions/workflows/mailtrad.yml).

La CI **📦 Paquets des programmes** produit pour chacun :

| Plateforme | Paquet |
|---|---|
| 🪟 Windows | `<NomDuProjet>1.0.exe` |
| 🍎 macOS (Intel **et** Apple Silicon) | `<NomDuProjet>1.0.pkg` |

Les paquets macOS sont **universels (universal2)**. Chaque application est
installée dans `/Applications` puis testée avant publication. Les paquets sont
disponibles dans les artefacts de la CI et, lors d'une publication, dans la release
[`programmes-v1.0`](https://github.com/Victoiry/Nael/releases/tag/programmes-v1.0).

## ⬇️ Téléchargements (Mini To-Do, prêts à l'emploi)

→ **[GitHub Releases](https://github.com/Victoiry/Nael/releases)**

| Plateforme | Fichier |
|---|---|
| 🪟 Windows | `todolist.exe` (dans `todolist-windows.zip`) |
| 🍎 macOS (Intel **et** Apple Silicon) | `MiniToDo.app` (dans `MiniToDo-mac.zip`) |

> 🍎 **Première ouverture sur Mac** : l'app n'est pas signée par Apple.
> Si macOS la bloque : clic droit sur `MiniToDo.app` → **Ouvrir** → **Ouvrir**,
> ou *Réglages Système → Confidentialité & Sécurité → « Ouvrir quand même »*.

---

## 🧰 La boîte à outils

### 🔐 Générateur de mots de passe (`mots-de-passe/`)

Des mots de passe solides générés avec le module `secrets` (cryptographiquement sûr),
avec estimation de la force (entropie) et copie dans le presse-papiers.

```bash
python motdepasse.py                     # 1 mot de passe de 16 caractères
python motdepasse.py -l 24 -n 5          # 5 mots de passe de 24 caractères
python motdepasse.py --sans-symboles     # lettres + chiffres seulement
python motdepasse.py --copier            # copie dans le presse-papiers
```

### ⏱️ Minuteur Pomodoro (`pomodoro/`)

La technique 25 min de concentration / 5 min de pause, avec compte à rebours,
barre de progression, bip en fin de phase et bilan de session.

```bash
python pomodoro.py                       # session classique : 4 cycles de 25/5
python pomodoro.py --travail 50 --pause 10
python pomodoro.py --cycles 2 --silencieux
```

### 🗂️ Tri-fichiers (`tri-fichiers/`)

Range un dossier en sous-dossiers par catégorie : Images, Documents, Vidéos,
Musiques, Archives, Code, Exécutables, Autres. **Simulation par défaut** — il faut
`--appliquer` pour déplacer. Fichiers cachés et dossiers sont ignorés, et les noms
en conflit reçoivent un numéro : `photo(1).jpg`.

```bash
python tri-fichiers.py ~/Téléchargements              # simulation (rien n'est bougé)
python tri-fichiers.py ~/Téléchargements --appliquer  # trie vraiment
```

### 📐 Convertisseur d'unités (`convertisseur/`)

Longueurs, masses, températures, temps, données et vitesses — en français, hors ligne.

```bash
python convertisseur.py 5 km en mi        # 5 km = 3.106855961 mi
python convertisseur.py 100 c en f        # 100 °C = 212 °F
python convertisseur.py 2,5 go en mo      # la virgule décimale fonctionne
python convertisseur.py --liste           # toutes les unités connues
python convertisseur.py                   # mode interactif (menus)
```

### 🔑 Hachage (`hachage/`)

Empreintes (checksums) MD5, SHA-1, SHA-256 et SHA-512 d'un fichier ou d'un texte,
avec mode vérification. Utile pour vérifier qu'un fichier n'a pas été altéré.

```bash
python hachage.py facture.pdf                 # les 4 empreintes du fichier
python hachage.py facture.pdf --algo sha256   # seulement SHA-256
python hachage.py --texte "bonjour"           # hacher du texte
python hachage.py photo.jpg --verifier <sha256>
```

### 🧮 Calculette (`calculette/`)

Évalue des expressions mathématiques **de façon sécurisée** (aucune instruction du
système ne peut être exécutée — testé !) : opérateurs, parenthèses, fonctions
(`sqrt`, `sin`, `cos`, `ln`, `log`, `round`, `min`, `max`…) et constantes (`pi`, `e`, `tau`).

```bash
python calculette.py "2 + 3 * (4 - 1)"    # 11
python calculette.py "sqrt(16) + pi"      # 7.14159265359
python calculette.py                      # mode interactif
```

### 🎲 Des (`des/`)

Dés, pile ou face et tirages au sort — parfait pour les jeux de plateau et
les décisions du groupe. Aléatoire vraiment impartial (module `secrets`).

```bash
python des.py                             # 1 dé 6 faces
python des.py 2d6+3                       # notation de jeu : NdX±M
python des.py pile                        # pile ou face (ou : face)
python des.py choix pizza burger sushi    # tirage au sort
python des.py tirage 1 100                # nombre aléatoire
```

### 💶 Dépenses (`depenses/`)

Note tes dépenses, consulte-les par mois et vois où part ton argent.

```bash
python depenses.py ajouter 12.50 "courses au marché"
python depenses.py liste                  # mois en cours
python depenses.py liste --tout           # tout l'historique
python depenses.py total                  # récap : total, moyenne, plus grosses
python depenses.py supprimer 3
```

Sauvegarde dans `depenses.json` (ignoré par Git).

### 🔍 Doublons (`doublons/`)

Trouve les fichiers identiques d'un dossier (méthode rapide : taille d'abord,
empreinte SHA-256 ensuite). **Lecture seule** : rien n'est jamais supprimé.

```bash
python doublons.py ~/Pictures             # analyse récursive
python doublons.py . --pas-profond        # dossier courant uniquement
python doublons.py . --min 1024           # ignorer les petits fichiers
```

### 📏 Poids-dossiers (`poids-dossiers/`)

Vois qui bouffe toute la place sur ton disque : sous-dossiers les plus lourds
(avec barres) et plus gros fichiers.

```bash
python poids-dossiers.py .                # dossier courant
python poids-dossiers.py ~/Téléchargements --profond 3 --top 15
```

### ⏱️ Chrono (`chrono/`)

Un chronomètre qui survit à la fermeture du terminal (état sauvegardé).

```bash
python chrono.py demarrer   # ➜ départ
python chrono.py tour       # ➜ note un temps intermédiaire
python chrono.py statut     # ➜ temps écoulé
python chrono.py arret      # ➜ résultat final
```

### 🏷️ Renomme (`renomme/`)

Renomme des fichiers en masse : remplacement de texte ou numérotation automatique.
**Simulation par défaut**, jamais d'écrasement.

```bash
python renomme.py photos --trouver "IMG" --remplacer "VACANCES"            # simulation
python renomme.py photos --trouver "IMG" --remplacer "VACANCES" --appliquer
python renomme.py photos --numeroter "photo" --appliquer                   # photo(01).jpg…
```

### 📅 Dates (`dates/`)

Le calculateur de dates : différences, âge exact, comptes à rebours, calcul
de dates dans le futur ou le passé. Accepte `demain`, `hier`, `aujourd'hui`…

```bash
python dates.py difference 25/12/2026 01/01/2027   # 7 jours
python dates.py age 15/06/1990                     # âge exact + prochain anniversaire
python dates.py rebours 25/12/2026 "Noël"          # plus que 21 jours !
python dates.py ajout 04/12/2026 +100j             # (aussi : -3sem, +2mois, +1ans)
python dates.py maintenant                         # aujourd'hui + n° de semaine
```

### 📝 Mots (`mots/`)

Compte mots, caractères, lignes, phrases… et estime le temps de lecture.
Parfait pour les écrits, mémos et rapports.

```bash
python mots.py "Votre texte ici"        # compte directement
python mots.py rapport.txt              # compte un fichier
cat rapport.md | python mots.py         # via pipe
python mots.py rapport.txt --mots-cles  # top 10 des mots (mots vides exclus)
```

### 🔎 Compare (`compare/`)

Compare deux fichiers texte ligne par ligne, avec couleurs, résumé et
pourcentage de similarité. Code de sortie type `diff` (0 = identiques).

```bash
python compare.py version1.txt version2.txt
python compare.py a.txt b.txt --contexte 5
```

### 🗃️ Sauvegarde (`sauvegarde/`)

Crée des archives ZIP horodatées de tes dossiers (`Documents-2026-12-04_18-30.zip`).
Fichiers cachés ignorés, garde-fou contre les boucles infinies.

```bash
python sauvegarde.py ~/Documents                  # → ./sauvegardes/
python sauvegarde.py ~/Documents --vers ~/Backups # destination au choix
python sauvegarde.py --vers ~/Backups --liste     # lister les sauvegardes
```

### 🔗 Encodeur (`encodeur/`)

Encode et décode du Base64 et des URL — pratique pour les fichiers binaires,
les jetons d'API, les liens…

```bash
python encodeur.py b64 enc "Bonjour"            # → Qm9uam91cg==
python encodeur.py b64 dec "Qm9uam91cg=="       # → Bonjour
python encodeur.py url enc "ça va ?"            # → %C3%A7a%20va%20%3F
python encodeur.py b64 enc --fichier image.png  # encode un fichier binaire
```

### 📯 Morse (`morse/`)

Convertit texte ↔ code Morse avec détection automatique. Les accents sont
simplifiés (é → E), les mots séparés par `/`.

```bash
python morse.py "Le café est prêt"     # → .-.. . / -.-. .- ..-. . / ...
python morse.py "... --- ..."          # → SOS
```

---

## 📝 Mini To-Do (`minitodo/`)

Un mini logiciel de liste de tâches dans le terminal.

### Utilisation

```bash
python todo.py "Acheter du pain"   # ➜ ajouter une tâche directement
python todo.py liste               # ➜ voir la liste
python todo.py finir 1             # ➜ cocher la tâche n°1
python todo.py supprimer 2         # ➜ supprimer la tâche n°2
python todo.py tout-fini           # ➜ tout cocher d'un coup
python todo.py                     # ➜ mode interactif (menu)
python todo.py aide                # ➜ l'aide
```

Sur Windows, double-clique sur `todolist.exe` : une fenêtre de terminal s'ouvre,
tape le texte d'une tâche puis Entrée pour l'ajouter (`quit` pour fermer).

### Sauvegarde

- Version script : `todo.json` à côté de `todo.py` (ignoré par Git).
- Version exe : `%APPDATA%\MiniToDo\todo.json`.
- Version app Mac : `~/Library/Application Support/MiniToDo/todo.json`.

---

## 🏃 Petit Garçon Runner (`garcon-runner/`)

Un jeu arcade simple et amusant où vous jouez un petit garçon qui court et saute !

### 🎮 Comment jouer

- **ESPACE** = Sauter
- **R** = Recommencer après Game Over
- Évitez les arbres 🌳
- Collectez les pièces 🪙, les billets 💵 et les donuts 🍩

### 📊 Scoring

- **Score** : points au fil du temps
- **Donut** : +10 points
- **Pièce** : +15 argent
- **Billet** : +50 argent

### 🔧 Installation & Lancement

1. Téléchargez le fichier `garcon runner.exe` (dans ce dossier)
2. Double-cliquez pour lancer le jeu
3. Amusez-vous ! 🎮

Le code source du jeu est dans `garcon runner source.py` (nécessite [pygame](https://www.pygame.org/)).

---

## ⌨️ ShortAction (`shortaction/`)

Ma première « vraie » application de bureau : un gestionnaire de **raccourcis
clavier personnalisés**, pensé d'abord pour macOS (Windows en option).
Python + PySide6, 100 % open source (MIT), 6 langues, zéro donnée envoyée.

- assistant de création en 5 étapes (conditions, touches, action…),
- tableau de bord avec statistiques d'utilisation,
- page Test avec détection des touches en temps réel,
- thèmes clair/sombre, profils multiples, export/import,
- n'intercepte jamais les champs de mot de passe (entrée sécurisée macOS).

👉 Installation, captures et documentation : [`shortaction/README.md`](shortaction/README.md)

---

## 🩺 DepotScore (`depotscore/`)

Un outil qui **vérifie la complétude de dépôts GitHub** et leur attribue un
**score sur 100**. Pour chaque dépôt : à quoi il sert, ce qui manque, et un
lien de téléchargement (release adaptée à votre système, sinon code source ZIP).

```bash
python depotscore/depotscore.py Victoiry           # tous les dépôts d'un compte
python depotscore/depotscore.py Victoiry/Nael      # un seul dépôt
python depotscore/depotscore.py --moi --details    # vos dépôts, critères détaillés
python depotscore/depotscore.py --moi --format markdown -o rapport.md
```

Les 9 critères (README, licence, contenu, documentation, tests, CI, release,
maintenance…) sont détaillés dans [`depotscore/README.md`](depotscore/README.md).

---

## 🌊 Sillage (`sillage/`)

Une vraie application de **mémorisation par répétition espacée**, 100 % locale.
Créez vos cartes, révisez au bon moment, suivez votre série et votre rétention.
Aucun compte, aucune donnée envoyée, aucune dépendance.

- paquets, cartes, astuces et tags,
- sessions plein écran avec réponses au clavier (Espace, 1–4),
- tableau de bord et statistiques, thème clair/sombre,
- import/export JSON, export CSV, trois paquets de démonstration,
- installable avec `pip install .` puis la commande `sillage`.

```bash
cd sillage
python main.py          # ou : python -m pip install . && sillage
```

👉 Présentation, algorithme et API : [`sillage/README.md`](sillage/README.md)

---

## 📝 Auteur

Victoiry

---

Amusez-vous bien ! 🚀
