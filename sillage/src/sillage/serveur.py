# -*- coding: utf-8 -*-
"""Serveur HTTP local et API JSON de Sillage (bibliothèque standard)."""

import argparse
import csv
import io
import json
import mimetypes
import os
import sys
import threading
import traceback
import urllib.parse
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Optional, Tuple

from . import NOM, __version__
from .demo import charger_demo
from .magasin import ErreurMagasin, Introuvable, Magasin, Validation
from .modeles import vers_iso
from .ordonnanceur import previsualiser
from .statistiques import calculer_statistiques

DOSSIER_WEB = Path(__file__).resolve().parent / "web"
TAILLE_MAX_REQUETE = 10 * 1024 * 1024


class ServeurSillage(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, adresse: Tuple[str, int], magasin: Magasin):
        self.magasin = magasin
        super().__init__(adresse, Gestionnaire)


class Gestionnaire(BaseHTTPRequestHandler):
    server: ServeurSillage
    protocol_version = "HTTP/1.1"

    # -- méthodes HTTP ------------------------------------------------------

    def do_GET(self):
        self._gerer("GET")

    def do_POST(self):
        self._gerer("POST")

    def do_PATCH(self):
        self._gerer("PATCH")

    def do_DELETE(self):
        self._gerer("DELETE")

    def log_message(self, format, *args):
        if os.environ.get("SILLAGE_JOURNAL"):
            sys.stderr.write("%s — %s\n" % (self.address_string(), format % args))

    # -- plomberie ----------------------------------------------------------

    def _gerer(self, methode: str) -> None:
        analyse = urllib.parse.urlparse(self.path)
        chemin = analyse.path
        try:
            if chemin.startswith("/api/"):
                self._api(methode, chemin, urllib.parse.parse_qs(analyse.query))
            elif methode == "GET":
                self._fichier_statique(chemin)
            else:
                self._erreur(405, "Méthode non autorisée.")
        except Introuvable as erreur:
            self._erreur(404, str(erreur))
        except (Validation, ValueError) as erreur:
            self._erreur(400, str(erreur))
        except ErreurMagasin as erreur:
            self._erreur(400, str(erreur))
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception:
            traceback.print_exc()
            self._erreur(500, "Une erreur interne est survenue.")

    def _lire_json(self) -> dict:
        try:
            longueur = int(self.headers.get("Content-Length", 0) or 0)
        except ValueError:
            raise Validation("En-tête Content-Length invalide.") from None
        if longueur > TAILLE_MAX_REQUETE:
            raise Validation("Requête trop volumineuse (10 Mo maximum).")
        if longueur == 0:
            return {}
        brut = self.rfile.read(longueur)
        try:
            donnees = json.loads(brut.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise Validation("Le corps de la requête n'est pas du JSON valide.") from None
        if not isinstance(donnees, dict):
            raise Validation("Le corps JSON doit être un objet.")
        return donnees

    def _json(self, donnees, code: int = 200) -> None:
        contenu = json.dumps(donnees, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(contenu)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(contenu)

    def _erreur(self, code: int, message: str) -> None:
        self._json({"erreur": message}, code)

    def _octets(self, contenu: bytes, type_mime: str, code: int = 200,
                telechargement: Optional[str] = None) -> None:
        self.send_response(code)
        self.send_header("Content-Type", type_mime)
        self.send_header("Content-Length", str(len(contenu)))
        self.send_header("X-Content-Type-Options", "nosniff")
        if telechargement:
            self.send_header(
                "Content-Disposition",
                f'attachment; filename="{telechargement}"',
            )
        self.end_headers()
        self.wfile.write(contenu)

    def _fichier_statique(self, chemin: str) -> None:
        relatif = urllib.parse.unquote(chemin).lstrip("/") or "index.html"
        racine = DOSSIER_WEB.resolve()
        cible = (racine / relatif).resolve()
        try:
            cible.relative_to(racine)
        except ValueError:
            self._erreur(403, "Accès refusé.")
            return
        if not cible.is_file():
            self._erreur(404, "Fichier introuvable.")
            return
        type_mime = mimetypes.guess_type(str(cible))[0] or "application/octet-stream"
        if cible.suffix == ".js":
            type_mime = "text/javascript; charset=utf-8"
        elif cible.suffix in (".html", ".css", ".svg", ".json", ".webmanifest"):
            type_mime += "; charset=utf-8"
        self.send_response(200)
        self.send_header("Content-Type", type_mime)
        self.send_header("Content-Length", str(cible.stat().st_size))
        self.send_header("Cache-Control", "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        # La preview Arena affiche l'application dans un cadre. Ce mode est
        # explicitement activé par SILLAGE_PREVIEW ; l'installation locale
        # conserve par défaut la protection contre l'intégration.
        preview = os.environ.get("SILLAGE_PREVIEW") == "1"
        if not preview:
            self.send_header("X-Frame-Options", "DENY")
        ancetres = (
            "frame-ancestors https://arena.ai https://*.arena.ai "
            "https://e2b.app https://*.e2b.app"
            if preview else "frame-ancestors 'none'"
        )
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; script-src 'self'; "
            "style-src 'self' 'unsafe-inline'; img-src 'self' data:; "
            "connect-src 'self'; object-src 'none'; base-uri 'none'; "
            + ancetres,
        )
        self.end_headers()
        self.wfile.write(cible.read_bytes())

    # -- API ----------------------------------------------------------------

    def _api(self, methode: str, chemin: str, query: dict) -> None:
        magasin = self.server.magasin
        morceaux = [urllib.parse.unquote(m) for m in chemin.split("/") if m]
        # morceaux[0] == "api"
        if morceaux == ["api", "sante"] and methode == "GET":
            self._json({"ok": True, "application": NOM, "version": __version__})
            return
        if morceaux == ["api", "etat"] and methode == "GET":
            self._json(self._etat())
            return
        if morceaux == ["api", "statistiques"] and methode == "GET":
            self._json(calculer_statistiques(magasin))
            return
        if morceaux == ["api", "parametres"]:
            if methode == "GET":
                self._json(magasin.obtenir_parametres().vers_dict())
                return
            if methode == "PATCH":
                self._json(magasin.modifier_parametres(**self._lire_json()).vers_dict())
                return
        if morceaux == ["api", "session"] and methode == "GET":
            paquet_id = self._parametre(query, "paquet_id")
            limite = self._entier(query, "limite", 0, maximum=500)
            cartes = magasin.cartes_a_reviser(paquet_id=paquet_id, limite=limite)
            self._json({
                "cartes": [c.vers_dict() for c in cartes],
                "previsualisations": {
                    c.id: {str(note): texte for note, texte in previsualiser(c).items()}
                    for c in cartes
                },
            })
            return
        if morceaux == ["api", "revisions"] and methode == "POST":
            corps = self._lire_json()
            carte, revision = magasin.enregistrer_revision(
                str(corps.get("carte_id", "")),
                int(corps.get("note", -1)),
                duree_ms=int(corps.get("duree_ms", 0) or 0),
            )
            self._json({
                "carte": carte.vers_dict(),
                "revision": revision.vers_dict(),
                "previsualisation": {
                    str(n): t for n, t in previsualiser(carte).items()
                },
            }, 201)
            return
        if morceaux == ["api", "paquets"]:
            if methode == "GET":
                compteurs = magasin.compter_par_paquet()
                paquets = []
                for paquet in magasin.lister_paquets():
                    donnees = paquet.vers_dict()
                    donnees["compteurs"] = compteurs.get(
                        paquet.id, {"total": 0, "nouvelles": 0, "dues": 0}
                    )
                    paquets.append(donnees)
                self._json({"paquets": paquets})
                return
            if methode == "POST":
                corps = self._lire_json()
                paquet = magasin.creer_paquet(
                    str(corps.get("nom", "")),
                    str(corps.get("description", "")),
                    str(corps.get("couleur", "#e76f51")),
                    str(corps.get("icone", "📚")),
                )
                self._json(paquet.vers_dict(), 201)
                return
        if len(morceaux) == 3 and morceaux[:2] == ["api", "paquets"]:
            paquet_id = morceaux[2]
            if methode == "GET":
                paquet = magasin.obtenir_paquet(paquet_id)
                self._json({
                    "paquet": paquet.vers_dict(),
                    "cartes": [c.vers_dict() for c in magasin.lister_cartes(paquet_id)],
                })
                return
            if methode == "PATCH":
                self._json(magasin.modifier_paquet(paquet_id, **self._lire_json()).vers_dict())
                return
            if methode == "DELETE":
                magasin.supprimer_paquet(paquet_id)
                self._json({"ok": True})
                return
        if morceaux == ["api", "cartes"]:
            if methode == "GET":
                paquet_id = self._parametre(query, "paquet_id")
                self._json({
                    "cartes": [c.vers_dict() for c in magasin.lister_cartes(paquet_id)]
                })
                return
            if methode == "POST":
                corps = self._lire_json()
                tags = corps.get("tags", [])
                if isinstance(tags, str):
                    tags = [t.strip() for t in tags.split(",") if t.strip()]
                carte = magasin.creer_carte(
                    str(corps.get("paquet_id", "")),
                    str(corps.get("recto", "")),
                    str(corps.get("verso", "")),
                    str(corps.get("astuce", "")),
                    tags,
                )
                self._json(carte.vers_dict(), 201)
                return
        if len(morceaux) == 3 and morceaux[:2] == ["api", "cartes"]:
            carte_id = morceaux[2]
            if methode == "PATCH":
                self._json(magasin.modifier_carte(carte_id, **self._lire_json()).vers_dict())
                return
            if methode == "DELETE":
                magasin.supprimer_carte(carte_id)
                self._json({"ok": True})
                return
        if morceaux == ["api", "lecons"]:
            if methode == "GET":
                self._json({"lecons": magasin.lister_lecons()})
                return
            if methode == "POST":
                corps = self._lire_json()
                sections = corps.get("sections")
                if not sections and corps.get("contenu"):
                    contenu = str(corps.get("contenu", "")).strip()
                    titre_section = str(corps.get("titre_section", "À retenir"))
                    if contenu.startswith("# "):
                        premiere, _, reste = contenu.partition("\n")
                        titre_section = premiere[2:].strip() or titre_section
                        contenu = reste.strip()
                    sections = [{"titre": titre_section, "texte": contenu}]
                lecon = magasin.creer_lecon(
                    str(corps.get("titre", "")),
                    str(corps.get("description", "")),
                    str(corps.get("niveau", "Débutant")),
                    int(corps.get("duree_minutes", 10) or 10),
                    sections,
                    corps.get("cartes") or [],
                )
                self._json(lecon.vers_dict(), 201)
                return
        if len(morceaux) == 3 and morceaux[:2] == ["api", "lecons"]:
            lecon_id = morceaux[2]
            if methode == "GET":
                lecon = magasin.obtenir_lecon(lecon_id)
                donnees = lecon.vers_dict()
                donnees["progression"] = next(
                    (
                        element["progression"]
                        for element in magasin.lister_lecons()
                        if element["id"] == lecon_id
                    ),
                    {},
                )
                self._json({"lecon": donnees})
                return
            if methode == "PATCH":
                self._json(
                    magasin.modifier_lecon(lecon_id, **self._lire_json()).vers_dict()
                )
                return
            if methode == "DELETE":
                magasin.supprimer_lecon(lecon_id)
                self._json({"ok": True})
                return
        if len(morceaux) == 4 and morceaux[:2] == ["api", "lecons"]:
            lecon_id, action = morceaux[2], morceaux[3]
            if action == "progression" and methode == "POST":
                corps = self._lire_json()
                self._json(magasin.enregistrer_progression_lecon(
                    lecon_id,
                    int(corps.get("etape", 0) or 0),
                    bool(corps.get("terminee", False)),
                ))
                return
            if action == "installer" and methode == "POST":
                self._json(magasin.installer_lecon(lecon_id), 201)
                return
        if morceaux == ["api", "demo"] and methode == "POST":
            corps = self._lire_json()
            self._json(charger_demo(magasin, remplacer=bool(corps.get("remplacer"))))
            return
        if morceaux == ["api", "export"] and methode == "GET":
            contenu = json.dumps(
                magasin.exporter(), ensure_ascii=False, indent=2
            ).encode("utf-8")
            self._octets(
                contenu, "application/json; charset=utf-8",
                telechargement="sillage-export.json",
            )
            return
        if morceaux == ["api", "export.csv"] and methode == "GET":
            paquet_id = self._parametre(query, "paquet_id")
            sortie = io.StringIO()
            writer = csv.writer(sortie)
            writer.writerow(["recto", "verso", "astuce", "tags"])
            for carte in magasin.lister_cartes(paquet_id):
                writer.writerow([
                    carte.recto, carte.verso, carte.astuce, ", ".join(carte.tags)
                ])
            self._octets(
                sortie.getvalue().encode("utf-8-sig"),
                "text/csv; charset=utf-8",
                telechargement="sillage-cartes.csv",
            )
            return
        if morceaux == ["api", "import"] and methode == "POST":
            corps = self._lire_json()
            mode = str(corps.get("mode", "remplacer"))
            donnees = corps.get("donnees", corps)
            self._json(magasin.importer(donnees, mode=mode))
            return
        if morceaux == ["api", "reinitialiser"] and methode == "POST":
            corps = self._lire_json()
            if corps.get("confirmation") != "EFFACER":
                raise Validation("Confirmation requise pour effacer les données.")
            magasin.reinitialiser()
            self._json({"ok": True})
            return
        self._erreur(404, "Route API inconnue.")

    def _etat(self) -> dict:
        magasin = self.server.magasin
        compteurs = magasin.compter_par_paquet()
        paquets = []
        for paquet in magasin.lister_paquets(inclure_archives=True):
            donnees = paquet.vers_dict()
            donnees["compteurs"] = compteurs.get(
                paquet.id, {"total": 0, "nouvelles": 0, "dues": 0}
            )
            paquets.append(donnees)
        statistiques = calculer_statistiques(magasin)
        statistiques["session_disponible"] = len(magasin.cartes_a_reviser())
        lecons = magasin.lister_lecons()
        return {
            "statistiques": statistiques,
            "paquets": paquets,
            "lecons": {
                "liste": lecons,
                "total": len(lecons),
                "terminees": sum(
                    1 for lecon in lecons if lecon["progression"]["terminee"]
                ),
            },
            "parametres": magasin.obtenir_parametres().vers_dict(),
            "maintenant": vers_iso(),
        }

    @staticmethod
    def _parametre(query: dict, nom: str) -> Optional[str]:
        valeurs = query.get(nom)
        return valeurs[0] if valeurs and valeurs[0] else None

    @staticmethod
    def _entier(query: dict, nom: str, defaut: int = 0, maximum: int = 1000) -> int:
        try:
            return min(maximum, max(0, int(query.get(nom, [defaut])[0])))
        except (TypeError, ValueError):
            return defaut


def construire_parseur() -> argparse.ArgumentParser:
    parseur = argparse.ArgumentParser(
        prog="sillage",
        description="🌊 Sillage — révise au bon moment, retiens pour longtemps.",
    )
    parseur.add_argument("--port", type=int, default=8765, help="port local (défaut : 8765)")
    parseur.add_argument(
        "--hote", default="127.0.0.1",
        help="adresse d'écoute (défaut : 127.0.0.1, local uniquement)",
    )
    parseur.add_argument("--donnees", help="dossier de données (ou SILLAGE_DONNEES)")
    parseur.add_argument(
        "--sans-navigateur", action="store_true", help="ne pas ouvrir le navigateur"
    )
    parseur.add_argument("--version", action="version", version=f"{NOM} {__version__}")
    return parseur


def main(argv=None) -> int:
    args = construire_parseur().parse_args(argv)
    if args.donnees:
        os.environ["SILLAGE_DONNEES"] = args.donnees
    try:
        magasin = Magasin()
    except ErreurMagasin as erreur:
        print(f"❌ {erreur}", file=sys.stderr)
        return 1

    serveur = None
    for port in range(args.port, args.port + 20):
        try:
            serveur = ServeurSillage((args.hote, port), magasin)
            break
        except OSError:
            continue
    if serveur is None:
        print("❌ Aucun port disponible entre "
              f"{args.port} et {args.port + 19}.", file=sys.stderr)
        return 1

    port_reel = serveur.server_address[1]
    url = f"http://{args.hote}:{port_reel}"
    if args.hote == "0.0.0.0":
        url = f"http://127.0.0.1:{port_reel}"
        print("⚠️  Écoute sur toutes les interfaces : utilisez un réseau de confiance.")
    print(f"🌊 {NOM} {__version__} — {url}")
    print(f"   Données : {magasin.chemin}")
    print("   Ctrl+C pour arrêter.")
    if not args.sans_navigateur:
        threading.Timer(0.7, lambda: webbrowser.open(url)).start()
    try:
        serveur.serve_forever()
    except KeyboardInterrupt:
        print("\nÀ bientôt 👋")
    finally:
        serveur.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())