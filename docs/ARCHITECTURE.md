# Architecture technique

## 1. Principes

Kubernetes est au centre du projet. Le modèle, les prompts, le code, les outils OpenCode et les traces PostgreSQL restent sur l’infrastructure locale. Aucun fournisseur d’inférence cloud, OpenStack ou RAG n’est utilisé.

La base Kustomize décrit cinq Services dans quatre namespaces. Les overlays changent uniquement les ressources, le modèle, le stockage, le GPU et l’accès distant.

## 2. Topologie

```mermaid
flowchart TD
    User[Machine autorisée group:soutenance]
    TS[Réseau privé Tailscale]
    Edge[edge-gateway : Tailscale + Caddy]
    OC[OpenCode]
    Proxy[llm-proxy ×2]
    LLM[llama-server ×1]
    DB[(PostgreSQL audit-db)]
    Model[(PV local-static /models)]
    Workspace[(PVC workspace)]
    PGData[(PVC pgdata)]

    User --> TS --> Edge --> OC --> Proxy
    Proxy --> LLM
    Proxy --> DB
    Model --> LLM
    Workspace --> OC
    PGData --> DB
```

| Composant | Workload | Namespace | Placement final |
|---|---|---|---|
| `edge-gateway` | Deployment ×1, Caddy + sidecar Tailscale | `edge-vpn` | Mini PC |
| `opencode` | Deployment ×1 | `ai-harness` | Mini PC |
| `llm-proxy` | Deployment ×2, RollingUpdate | `ai-harness` | Mini PC |
| `audit-db` | StatefulSet ×1 | `data-store` | Mini PC |
| `llama-server` | Deployment ×1, Recreate | `llm-core` | Desktop `gpu=amd` |

Le taint `gpu=amd:NoSchedule` réserve le Desktop au pod LLM, qui possède la tolération correspondante. Le laptop reproduit le label sans exiger le matériel GPU.

## 3. Deux réseaux

### `net-tailnet`

Le sidecar Tailscale est présent uniquement dans l’overlay final. Il utilise `/dev/net/tun` et la capacité `NET_ADMIN`, s’enregistre avec `tag:ai-harness` et publie Caddy en HTTPS sur le port 443 du tailnet. L’ACL Tailscale doit limiter ce tag à `group:soutenance`.

Aucun `NodePort`, `LoadBalancer` ou Ingress public n’est créé. Sur laptop, `kubectl port-forward` remplace temporairement cette entrée privée.

### `net-cluster`

K3s interconnecte les pods avec Flannel `wireguard-native`. Le chiffrement WireGuard protège la liaison LAN entre les deux nœuds. Le contrôleur NetworkPolicy intégré à K3s applique la micro-segmentation ; Traefik est désactivé.

## 4. Matrice Zero-Trust

Chaque namespace applique d’abord `default-deny-all` en ingress et egress. Les règles suivantes rouvrent uniquement les flux nécessaires.

| Source | Destination | Port | Décision |
|---|---|---|---|
| Tailscale autorisé | Caddy dans `edge-gateway` | HTTPS 443 | Autorisé par ACL Tailscale |
| `edge-gateway` | `opencode` | TCP 3000 | Autorisé |
| `edge-gateway` | `llm-proxy` | TCP 8080 | Autorisé pour OpenCode CLI/Desktop externe |
| `edge-gateway` | Internet hors RFC1918 | TCP 443, UDP 3478/41641 | Autorisé pour Tailscale/DERP |
| `opencode` | `llm-proxy` | TCP 8080 | Autorisé |
| `llm-proxy` | `llama-server` | TCP 8000 | Autorisé |
| `llm-proxy` | `audit-db` | TCP 5432 | Autorisé |
| `edge-vpn`, `ai-harness` | CoreDNS | UDP/TCP 53 | Autorisé |
| `opencode` | Internet ou `llama-server` direct | Tout | Refusé |
| `llm-core`, `data-store` | Toute destination egress | Tout | Refusé |

Le DNS est volontairement absent de `llm-core` et `data-store`. L’initContainer du modèle utilise un chemin local et PostgreSQL n’a besoin d’aucune résolution sortante.

## 5. Stockage

### Poids du modèle

- StorageClass `local-static`, provisionneur `kubernetes.io/no-provisioner`, `WaitForFirstConsumer` et `Retain`.
- PVC `pvc-models-gguf` monté en lecture seule dans `/models`.
- Laptop : PV `hostPath` `/models`, capacité 1 Gi, petit GGUF Qwen2.5 0.5B.
- Final : PV local `/mnt/models-gguf`, capacité 50 Gi, affinité `gpu=amd`.
- Un initContainer BusyBox vérifie le SHA-256 avant tout démarrage de `llama-server`.
- Aucun téléchargement n’a lieu au démarrage du pod.

### Données réinscriptibles

- `pvc-opencode-workspace` : 20 Gi sur la cible, 2 Gi sur laptop, `local-path`, ReadWriteOnce.
- `pgdata` : 10 Gi, `volumeClaimTemplates` du StatefulSet PostgreSQL, `local-path`.
- `tailscale-state` : 1 Gi sur la cible, conserve l’identité et les clés du nœud Tailscale après recréation du pod.
- La table `llm_calls` conserve modèle, latence, statut HTTP et compteurs de tokens, sans prompt ni clé.

## 6. Proxy et streaming

`llm-proxy` expose `/v1/models`, `/v1/chat/completions` et `/v1/completions`. Il refuse tout modèle autre que `local-coder`, borne `max_tokens` à 512 sur laptop et 1024 sur la cible, puis force l’usage final dans les flux SSE. Chaque appel produit une ligne JSON sans contenu sensible et une ligne PostgreSQL.

Caddy désactive le buffering avec `flush_interval -1`, ce qui conserve le streaming SSE et les WebSockets d’OpenCode. Il route `/v1/*` vers `llm-proxy` pour les clients OpenCode CLI/Desktop externes, et toutes les autres routes vers l’interface OpenCode embarquée. Les sondes de disponibilité du proxy vérifient à la fois PostgreSQL et `llama-server`.

## 7. Environnements

### Laptop

- k3d avec K3s, un nœud, NetworkPolicies actives et WireGuard ;
- petit modèle CPU, contexte 16384, `GPU_LAYERS=0` ;
- images maison importées dans k3d ;
- aucun sidecar Tailscale, accès par port-forward ;
- ressources LLM limitées à 4 CPU et 3 Gi.

### Mini PC NixOS

Ryzen 7 6800H, 32 Go RAM, 512 Go NVMe. Serveur K3s et worker applicatif. Le module `minipc/configuration.nix` ouvre uniquement 6443, 10250 et 51820 sur les interfaces concernées.

### Desktop NixOS

Ryzen 9 9950X, RX 7900 GRE 16 Go, 32 Go RAM. Agent K3s, label/taint GPU et stockage des modèles. L’overlay final utilise l’image llama.cpp Vulkan, `GPU_LAYERS=99`, `/dev/dri` et `/dev/kfd`. Sous containerd, le conteneur LLM est explicitement privilégié pour autoriser les ioctls AMD ; RADV est forcé via `VK_ICD_FILENAMES` et `VK_DRIVER_FILES`. Le modèle retenu est Qwen3 14B Q4_K_M, téléchargé par `scripts/download-final-model.sh` et vérifié avec son SHA-256 officiel.

L’adresse du serveur K3s est obligatoire via `sovereignAI.minipcAddress`. Les tokens restent dans `/var/lib/sovereign-ai/secrets/k3s-token`, en root-only et jamais dans `/nix/store`.

## 8. Points encore dépendants du matériel

- adresse LAN du Mini PC ;
- validation Vulkan ou bascule éventuelle ROCm et permissions des périphériques AMD ;
- import des images maison dans containerd ou registry interne ;
- ACL et nom DNS Tailscale effectifs ;
- `flake.lock` commun généré depuis une machine NixOS.
