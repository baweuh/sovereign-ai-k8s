# Exigences et critères d’acceptation

## 1. Cadre

Projet **Containerization with Kubernetes 5IABD2**, année 2026-2027. Rendu final le 4 janvier 2027 et soutenance de 20 minutes avec présentation et démonstration live.

Objectif minimal retenu : application multi-tiers avec au moins trois services, deux réseaux et un stockage persistant.

## 2. Réponse du projet

| Exigence | Implémentation | Preuve |
|---|---|---|
| Trois services minimum | Cinq Services Kubernetes dans quatre namespaces | `kubectl get svc -A` et requête complète |
| Deux réseaux | Tailnet WireGuard + réseau K3s Flannel WireGuard | Schéma, interfaces et test d’accès privé |
| Un stockage minimum | PVC workspace, PVC PostgreSQL et PV statique du modèle | Persistance SQL et montage GGUF en lecture seule |
| Multi-tiers | Edge → OpenCode → proxy → LLM/PostgreSQL | Logs, réponse OpenAI et traces SQL |
| Kubernetes reproductible | Base Kustomize + overlays laptop/final | `kubectl apply -k` |
| Sécurité | Refus par défaut et flux explicitement autorisés | Tests réseau positifs et négatifs |
| Démonstration réelle | OpenCode via Tailscale sur le cluster final | Lecture/modification d’un fichier dans `/workspace` |

## 3. Composants obligatoires

### `edge-gateway`

Caddy et, sur la cible, sidecar Tailscale. Le pod ne publie aucun port public Kubernetes. Caddy transmet HTTP, SSE et WebSocket à OpenCode. L’accès est limité par les ACL Tailscale.

### `opencode`

Deployment non-root, capabilities supprimées, root filesystem en lecture seule et workspace persistant. La NetworkPolicy ne l’autorise qu’à joindre le proxy et CoreDNS. Il ne peut ni sortir sur Internet ni contourner le proxy.

### `llm-proxy`

Deployment stateless à deux replicas, rolling update, requests/limits et probes. Il impose `local-coder`, borne `max_tokens`, transmet les réponses et erreurs, puis écrit les métadonnées dans `llm_calls`. Aucun prompt ou secret n’est journalisé.

### `audit-db`

StatefulSet PostgreSQL 16, Service headless et PVC. Les credentials sont dans un Secret distinct dans `data-store` et `ai-harness`, car un Secret ne se partage pas entre namespaces. Le pod n’a aucun egress.

### `llama-server`

Deployment à un replica en stratégie `Recreate`, Service ClusterIP, placement `gpu=amd`, tolération du taint GPU et sondes HTTP. Le GGUF est monté par PV et validé par SHA-256 dans un initContainer avant chargement.

## 4. Exigences Kubernetes démontrables

- Deployments, Services et StatefulSet ;
- ConfigMaps et Secrets sans secrets réels dans Git ;
- stockage dynamique `local-path` et statique `local-static` ;
- readiness, liveness et startup probes ;
- requests et limits différenciés par overlay ;
- placement par label, affinité de PV et taint/tolération GPU ;
- NetworkPolicies ingress/egress dans quatre namespaces ;
- scaling et rolling update du proxy stateless ;
- recréation automatique des pods et persistance PostgreSQL ;
- intégrité du modèle avant démarrage ;
- streaming et audit d’une requête réelle.

## 5. Sécurité et limites

- Aucun accès direct public au LLM, au proxy, à PostgreSQL ou à l’API Kubernetes via Tailscale.
- Les secrets ne figurent ni dans Git ni dans la configuration NixOS/Nix store.
- Caddy utilise `NET_BIND_SERVICE`, Tailscale `NET_ADMIN`/`/dev/net/tun`. Le LLM final est l’unique conteneur privilégié, nécessaire aux ioctls AMD avec containerd et limité au namespace `llm-core`.
- Un seul GPU ne permet pas la haute disponibilité du LLM.
- Le stockage local nécessite une procédure de sauvegarde si les traces deviennent importantes.
- Le tailnet dépend du plan de contrôle Tailscale et des relais DERP lorsque la connexion directe est impossible.

## 6. Définition de terminé

Le socle laptop est terminé lorsque les trois scripts de validation passent sur k3d. Le projet final est terminé lorsque :

- les deux nœuds NixOS sont `Ready` et les pods sont placés comme prévu ;
- le modèle final est chargé sur le GPU et son SHA-256 est validé ;
- les cinq Services, le streaming et l’audit fonctionnent ;
- les NetworkPolicies passent les mêmes tests ;
- PostgreSQL conserve ses traces après recréation ;
- une machine `group:soutenance` accède à OpenCode et une machine hors groupe échoue ;
- une tâche agentique réelle modifie un fichier dans `/workspace` ;
- le scénario de 20 minutes et une démonstration de secours ont été répétés.
