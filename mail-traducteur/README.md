# MailTrad — traduction native pour Apple Mail

**Projet séparé, en Swift / MailKit, pour macOS 15 (Sequoia) ou plus récent.**
Ce n’est ni un plugin Mail obsolète, ni une page web, ni une conversion des mails en texte brut.

## Ce que fait MailTrad

- Traduction automatique des messages étrangers en **français** par défaut ; la langue cible est modifiable.
- Affichage dans la fenêtre de lecture d’Apple Mail : le HTML de l’expéditeur est conservé, pas reconstruit en texte.
- Les tableaux, styles, mises en gras, liens (`href`, `mailto`, suivi), images `cid:` et pièces jointes restent intacts. Le moteur modifie uniquement les nœuds de texte et, optionnellement, l’objet.
- Un bandeau discret, comme Gmail, permet de revenir à l’original puis à la traduction. Le menu MailTrad fournit aussi ce basculement pour les mails en texte seul.
- Traduction Apple, sans clé API ni service tiers. Les modèles de langue peuvent être téléchargés par Apple ; le contenu n’est pas envoyé à un serveur MailTrad.
- L’original dans la boîte mail n’est jamais modifié, déplacé, marqué comme lu ni envoyé.

## Installation sur Mac

### Installer le DMG

1. Téléchargez directement **[`MailTrad-macOS.dmg`](https://github.com/Victoiry/Projet/releases/download/mailtrad-v1.0.0/MailTrad-macOS.dmg)** depuis la prérelease GitHub. Le fichier est aussi disponible dans l’artefact **MailTrad-macOS-DMG** du [workflow GitHub MailTrad](https://github.com/Victoiry/Projet/actions/workflows/mailtrad.yml) ; dans ce cas, extrayez d’abord le ZIP téléchargé par GitHub. Le DMG est un disque d’installation macOS compressé, pas une archive de sources.
2. Ouvrez le DMG et glissez **MailTrad.app** vers **Applications**. Lancez-le depuis `/Applications`. Le disque contient aussi un raccourci vers ce dossier.
3. Si macOS bloque une application téléchargée sans signature Developer ID, utilisez le clic droit → **Ouvrir**, puis **Ouvrir** ou les réglages **Confidentialité et sécurité**. Le build CI est signé localement (ad hoc), pas notarisé par Apple.
4. Dans Apple Mail : **Mail → Réglages → Extensions → MailTrad**. Activez l’extension. Si elle n’apparaît pas, quittez puis relancez Mail après avoir ouvert MailTrad.
5. Ouvrez un message étranger. Le premier message peut demander le téléchargement des langues Apple. La traduction apparaît si Mail appelle le point d’entrée documenté pour ce message ; le bandeau « Afficher l’original » permet de revenir à l’original.
6. Laissez l’app MailTrad active dans la barre des menus. Vous pouvez fermer sa fenêtre sans quitter l’app. L’option « Ouvrir MailTrad à la connexion » est disponible dans les réglages (l’app doit être dans `/Applications`).

### Construire soi-même

Installez **Xcode 16 ou plus récent** (SDK macOS 15) puis lancez :

```bash
cd mail-traducteur
./scripts/build.sh
```

Le script produit `build/MailTrad.app`, **`build/MailTrad-macOS.dmg`**, son empreinte `build/MailTrad-macOS.dmg.sha256` et, pour compatibilité, `build/MailTrad-macOS.zip`. Le DMG est vérifié et monté par le script, puis démonté. L’app et l’extension sont compilées pour **Apple Silicon et Intel** ; les deux architectures sont vérifiées avant le packaging.

Pour une signature Developer ID, définissez `SIGN_IDENTITY` avant de lancer le script. Pour notariser et agrafer le ticket, définissez aussi `NOTARY_PROFILE` (profil `notarytool` déjà configuré). Sans ces variables, la signature est ad hoc et le DMG n’est pas notarisé.

Vous pouvez aussi ouvrir `MailTrad.xcodeproj` dans Xcode et lancer le schéma `MailTrad`. Le projet contient deux cibles : l’app hôte et l’extension `.appex` intégrée.

## Démonstration

`fixtures/demo.eml` est un message anglais synthétique avec un tableau, un bouton, un lien, une image CID et une pièce jointe. Ouvrez-le dans Mail ou importez-le dans une boîte locale pour vérifier le rendu. Il ne contient aucune donnée réelle.

## Ce qui est conservé — et les limites

- Le HTML n’est pas sérialisé à nouveau : les balises, attributs, CSS, commentaires et références d’images restent à leur place. Les seules modifications concernent le texte visible et, si demandé, l’objet. Une traduction plus longue peut naturellement changer les retours à la ligne.
- Les pièces jointes, images, scripts/styles, code, éléments `translate="no"`/`notranslate`, URLs seules et adresses e-mail seules ne sont pas traduits. Le texte dans une image/PDF n’est pas traduit (pas d’OCR).
- Les messages signés/chiffrés, MIME mal formés, encodages inconnus ou messages trop volumineux restent à l’original. Limites : 10 Mo, 200 000 caractères et 1 000 segments.
- L’objet peut être traduit dans la copie d’affichage ; la liste des messages de Mail peut continuer à afficher l’objet original. L’option est désactivable.
- Les images distantes restent soumises aux réglages de confidentialité de Mail ; MailTrad ne les télécharge pas.
- MailKit n’expose pas une API dédiée « traduire le message ». MailTrad utilise le point d’entrée public de décodage d’affichage de MailKit et ne renvoie une copie que lorsque la traduction est prête. Il n’effectue aucun chiffrement ni signature et renvoie `nil` pour les messages protégés. Si une version de Mail ne fournit pas ce point d’entrée pour les messages ordinaires, l’original reste affiché ; le projet n’utilise pas d’API privée ni d’injection dans Mail.
- Ce projet vise **Apple Mail sur Mac**. iOS/iPadOS ne proposent pas ce type d’extension MailKit.

## Confidentialité et cache

Le cache est dans le conteneur sandbox de l’extension : `~/Library/Containers/com.victoiry.mailtrad.extension/Data/Library/Caches/MailTrad`. Il conserve au maximum 20 messages pendant une heure, avec des permissions privées (dossiers `0700`, fichiers `0600`). L’app hôte n’est pas sandboxée uniquement pour pouvoir échanger ces fichiers locaux avec l’extension ; elle n’a pas besoin d’accéder à votre boîte mail. Le bouton **Vider le cache** supprime les originaux et traductions temporaires. Aucun contenu n’est journalisé.

## Validation sur Mac

1. Ouvrez `fixtures/demo.eml` dans Apple Mail et vérifiez le tableau, le bouton, le lien et l’image CID dans l’original.
2. Activez MailTrad, ouvrez un message anglais et vérifiez que le texte devient français sans déplacer les éléments ni modifier les liens/pièces jointes.
3. Cliquez sur « Afficher l’original », puis « Afficher la traduction » ; vérifiez aussi le menu MailTrad si Mail bloque le lien personnalisé.
4. Ouvrez un message signé/chiffré et vérifiez qu’il reste inchangé. Testez également un message en texte seul et un message déjà français.

La compilation, l’activation dans Mail et le rendu réel doivent être vérifiés sur macOS : les tests Linux ci-dessous ne remplacent pas ce test d’intégration.

## Structure

| Chemin | Rôle |
|---|---|
| `Host/` | App SwiftUI/AppKit, réglages, menu et coordination de Translation |
| `Extension/` | Point d’entrée MailKit et affichage du message traduit |
| `Shared/` | Pont disque local, cache et moteur JavaScriptCore |
| `Resources/` | Moteur MIME/HTML et icônes |
| `scripts/build.sh` | Compilation Xcode, signature et vérification des architectures |
| `scripts/package.sh` | Création, montage et vérification du DMG ; ZIP et empreinte SHA-256 |
| `scripts/generate_project.py` | Génération reproductible du projet Xcode |
| `tests/` et `fixtures/` | Tests automatiques et message de démonstration |

## Tests et dépannage

```bash
./scripts/test.sh                 # tests Node + Python (Linux ou macOS)
./scripts/build.sh                # compilation universelle, signature locale et DMG (macOS)
hdiutil verify build/MailTrad-macOS.dmg
(cd build && shasum -a 256 -c MailTrad-macOS.dmg.sha256)
```

Si l’extension n’apparaît pas : ouvrez MailTrad depuis `/Applications`, relancez Mail, puis vérifiez :

```bash
pluginkit -m -i com.victoiry.mailtrad.extension
```

Pour réactiver une extension désactivée : `pluginkit -e use -i com.victoiry.mailtrad.extension`. Si Mail n’affiche pas la traduction, rouvrez le message ou utilisez « Réessayer » dans l’app. Le bouton du bandeau utilise le schéma local `mailtrad://` ; le menu MailTrad reste disponible si Mail bloque ce lien.

Références Apple : [MailKit](https://developer.apple.com/documentation/mailkit), [Translation](https://developer.apple.com/documentation/translation).
