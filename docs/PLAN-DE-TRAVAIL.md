# Plan de travail

## Étape 1 — Migrer l’architecture

- [x] Remplacer Cloudflare et l’Ingress public par Tailscale + Caddy.
- [x] Remplacer kubeadm/Debian par K3s/NixOS sur les deux machines finales.
- [x] Définir quatre namespaces et cinq Services.
- [x] Ajouter OpenCode, le proxy stateless et la table `llm_calls`.
- [x] Conserver une base Kustomize et séparer les overlays laptop/final.
- [x] Créer les modules `desktop/` et `minipc/`.

Critère de sortie : les manifests et la documentation décrivent une seule architecture cohérente.

## Étape 2 — Exécuter le socle sur laptop

- [x] Vérifier le petit GGUF et son SHA-256.
- [x] Écrire le script de création k3d/K3s sans Traefik.
- [x] Conteneuriser `llm-proxy` et OpenCode avec des versions épinglées.
- [x] Ajouter les PVC, PV, probes, ressources et NetworkPolicies.
- [x] Créer le cluster et attendre tous les pods.
- [x] Valider l’interface OpenCode via Caddy.
- [x] Valider réponse JSON, streaming, modèle imposé et traces SQL.

Commandes :

```bash
bash scripts/deploy-laptop.sh
bash scripts/smoke-test.sh
```

Critère de sortie : les cinq Services fonctionnent ensemble sur le laptop.

## Étape 3 — Prouver réseau, stockage et cycle de vie

- [x] Vérifier les flux autorisés proxy → LLM/PostgreSQL.
- [x] Bloquer Internet pour OpenCode et le contournement du proxy.
- [x] Bloquer tout egress depuis `llm-core` et `data-store`.
- [x] Recréer PostgreSQL et comparer les traces avant/après.
- [x] Supprimer un pod du proxy et vérifier sa recréation sans perdre le second.
- [x] Effectuer une rolling update et un rollback du proxy.
- [x] Vérifier le log `model.gguf: OK` et le placement `gpu=amd`.

```bash
bash scripts/test-network-policies.sh
bash scripts/test-persistence.sh
kubectl delete pod -n ai-harness -l app=llm-proxy --wait=false
kubectl rollout status -n ai-harness deployment/llm-proxy
```

Critère de sortie : les mécanismes Kubernetes de soutenance sont répétables.

## Étape 4 — Réaliser une tâche OpenCode

- [x] Ouvrir OpenCode via `edge-gateway` et valider une session LLM sans outils.
- [x] Demander la lecture puis la modification d’un petit fichier de `/workspace`.
- [x] Vérifier le diff dans le workspace.
- [x] Retrouver les appels dans PostgreSQL.
- [ ] Préparer une tâche courte et identique pour la démonstration finale.

Critère de sortie : OpenCode utilise exclusivement le modèle local à travers le proxy. Le 0.5B laptop a validé ce chemin avec les outils désactivés ; la modification de fichier et l’exécution des tests ont ensuite été validées avec Qwen3 14B et l’agent Build.

## Étape 5 — Préparer NixOS sans accès au matériel

- [x] Écrire le serveur K3s du Mini PC avec firewall et WireGuard.
- [x] Écrire l’agent du Desktop avec label/taint GPU et dossier des modèles.
- [x] Paramétrer l’adresse du Mini PC avec `sovereignAI.minipcAddress`.
- [x] Garder les tokens dans `/var/lib/sovereign-ai/secrets/k3s-token`, en root-only persistant.
- [x] Préparer le PV `/mnt/models-gguf` et l’image Vulkan.
- [x] Retenir Qwen3 14B Q4_K_M et intégrer son SHA-256 officiel.
- [x] Préparer l’export/import des images AMD64 avec sommes de contrôle.
- [x] Persister l’état Tailscale et fournir l’ACL `group:soutenance`.
- [x] Ajouter les scripts de déploiement, validation et démonstration OpenCode.
- [ ] Générer un `flake.lock` commun depuis NixOS.
- [x] Vérifier la syntaxe/évaluation Nix sur les machines cibles.

Critère de sortie actuel : les fichiers sont prêts, sans prétendre qu’ils ont été appliqués au matériel inaccessible.

## Étape 6 — Assembler le cluster final

- [x] Importer les modules dans les configurations NixOS principales.
- [x] Configurer la liaison réseau et l’adresse LAN du Mini PC.
- [x] Installer les tokens root-only et démarrer K3s.
- [x] Joindre le Desktop et vérifier les deux nœuds `Ready`.
- [x] Copier le GGUF final dont le SHA-256 officiel est déjà renseigné dans l’overlay.
- [x] Importer les images maison dans containerd ou configurer un registry interne.
- [x] Valider `/dev/kfd`, `/dev/dri`, Vulkan et l’utilisation réelle du GPU.

Critère de sortie : `llama-server` charge le modèle final sur le Desktop.

## Étape 7 — Déployer les cinq services et Tailscale

- [x] Créer le tag `tag:ai-harness` et l’ACL `group:soutenance`.
- [x] Générer une clé Tailscale éphémère et créer le Secret.
- [x] Appliquer `deploy/overlays/final`.
- [ ] Vérifier l’interface Web et les WebSockets depuis le téléphone.
- [x] Rejouer tous les tests fonctionnels, réseau, stockage et résilience.
- [ ] Tester l’accès autorisé et l’échec depuis une machine hors groupe.

```bash
TS_AUTHKEY="<cle-taguee-ephemere>" bash scripts/deploy-final.sh
bash scripts/validate-final.sh
```

Critère de sortie : OpenCode fonctionne depuis le tailnet avec le GPU du Desktop.

## Étape 8 — Répéter la soutenance

- [ ] Répéter le scénario de 20 minutes.
- [ ] Préparer les commandes et la matrice de flux dans les slides.
- [ ] Enregistrer une vidéo de secours et capturer nœuds, pods, PV/PVC et logs.
- [ ] Prévoir un partage de connexion mobile si le réseau local bloque UDP.
- [ ] Vérifier qu’aucun secret ou GGUF n’est suivi par Git.

Aucun bonus (Helm, HPA, observabilité) ne doit retarder les étapes précédentes.
