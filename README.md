# Harnais IA souverain sur Kubernetes

## Présentation

Ce projet déploie une plateforme de développement assisté par IA entièrement locale pour le modèle, les prompts, le code et l’exécution des outils. Kubernetes orchestre cinq services répartis dans quatre namespaces, avec stockage persistant et micro-segmentation Zero-Trust.

L’accès distant utilise un réseau privé Tailscale. La cible finale est un cluster K3s sur deux machines NixOS ; le développement se fait immédiatement sur le laptop avec k3d.

## Architecture

```text
Poste autorisé Tailscale
          │ HTTPS
          ▼
edge-gateway : Tailscale + Caddy
          │ HTTP/SSE/WebSocket
          ▼
OpenCode dans ai-harness
          │
          ▼
llm-proxy ×2 ───────────────► PostgreSQL audit-db
          │                         PVC local-path
          ▼
llama-server ×1 ────────────► /models/model.gguf
                                  PV local-static
```

| Namespace | Service | Rôle |
|---|---|---|
| `edge-vpn` | `edge-gateway-svc:8080` | Accès Tailscale et reverse proxy Caddy |
| `ai-harness` | `opencode-svc:3000` | Interface et harnais OpenCode sandboxé |
| `ai-harness` | `llm-proxy-svc:8080` | API OpenAI, quotas, streaming et audit |
| `data-store` | `audit-db-svc:5432` | PostgreSQL 16 en StatefulSet |
| `llm-core` | `llama-svc:8000` | Inférence llama.cpp sur GGUF local |

La matrice réseau et le détail des stockages sont dans [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Démarrage sur le laptop

Prérequis : Docker démarré, `kubectl`, `k3d`, `curl`, Python 3 et Bash. Environ 8 Go de mémoire doivent être disponibles pour Docker.

```bash
bash scripts/deploy-laptop.sh
```

Le script :

- télécharge une seule fois le petit modèle Qwen2.5 0.5B Instruct Q4_K_M et vérifie son SHA-256 ;
- crée un cluster K3s mono-nœud avec k3d, sans Traefik, avec WireGuard et le label `gpu=amd` ;
- construit et importe les images `llm-proxy` et `opencode-harness` ;
- crée les Secrets PostgreSQL sans les afficher ;
- applique `deploy/overlays/laptop` et attend les cinq services.

Ouvrir ensuite l’accès local et Tailscale avec une seule commande :

```bash
bash scripts/access-laptop-tailscale.sh
```

Puis ouvrir `http://127.0.0.1:18080`. Sur laptop, sélectionner l’agent **Chat** pour tester le dialogue sans outils avec le petit modèle. L’agent **Build** reste destiné aux tâches de code avec un modèle plus capable. Ce port-forward est réservé au développement ; la cible utilise uniquement Tailscale.

### Tester depuis un téléphone avec Tailscale

Après le déploiement, cette commande détecte l’adresse Tailscale du laptop et expose OpenCode sur le tailnet et en local :

```bash
bash scripts/access-laptop-tailscale.sh
```

Le terminal affiche une URL de la forme `http://100.x.x.x:18080`. Ouvrir cette URL dans le navigateur du téléphone avec l’application Tailscale active sur le même tailnet. Le port `18080` évite le port `8080`, qui peut déjà être utilisé par un ancien cluster `kind` sous Docker Desktop. Garder le terminal ouvert ; `Ctrl+C` arrête l’accès.

### Validation

Dans un autre terminal :

```bash
bash scripts/smoke-test.sh
bash scripts/test-network-policies.sh
bash scripts/test-persistence.sh
```

Ces scripts vérifient respectivement une session OpenCode via Caddy ainsi que l’inférence avec streaming/audit, les flux autorisés et interdits, puis la conservation des traces après recréation de PostgreSQL.

Résultats obtenus sur le laptop :

- nœud K3s `Ready`, cinq Services et tous les pods applicatifs `Ready` ;
- contrôle SHA-256 `/models/model.gguf: OK` et PV/PVC `Bound` ;
- session OpenCode transmise par Caddy au modèle local, réponse JSON et streaming validés ;
- modèle imposé et appels `llm_calls` vérifiés ;
- Internet et contournement du proxy bloqués pour OpenCode, egress bloqué dans `llm-core` et `data-store` ;
- traces PostgreSQL conservées après recréation du StatefulSet ;
- autoréparation, rolling update et rollback du proxy validés.

Le modèle 0.5B sert aux mécanismes Kubernetes et API. Il a montré une boucle d’outils lors d’un essai agentique ; la tâche de modification de fichier sera validée avec le modèle code final, sans présenter le petit modèle comme une cible de qualité.

Vérification manuelle de l’intégrité du modèle :

```bash
kubectl logs -n llm-core deployment/llama-server -c verify-model-integrity
kubectl get pods -A -o wide
```

## État du déploiement final

Le cluster est déployé sur `minipc` et `desktop`. L’accès privé est **https://edge-gateway.taile58237.ts.net**. Qwen3 14B utilise la RX 7900 GRE via Vulkan/RADV. Une tâche Build a corrigé `calculator.js` et validé les deux tests Node ; les tests réseau, de persistance et de cycle de vie passent.

### Commandes quotidiennes sur le cluster déjà installé

Démarrer K3s sur les deux machines si nécessaire :

```bash
sudo systemctl start k3s tailscaled
```

Puis vérifier et, si besoin, redéployer depuis le Mini PC :

```bash
cd /home/baweuh/sovereign-ai
kubectl get nodes
kubectl get pods -A
bash scripts/deploy-final.sh
bash scripts/validate-final.sh
```

Préparer la démonstration OpenCode :

```bash
bash scripts/prepare-opencode-demo.sh
```

### Utiliser OpenCode CLI ou Desktop

Le provider externe doit utiliser `https://edge-gateway.taile58237.ts.net/v1` et le modèle `local/local-coder`. Un exemple complet est disponible dans `examples/opencode.json`.

```bash
opencode run "Réponds exactement : CLI Kubernetes OK" --model local/local-coder
```

### Accès pour les camarades

Chaque camarade doit installer Tailscale et utiliser un compte ajouté à `group:soutenance` par l’administrateur du tailnet. Il peut ensuite :

- ouvrir directement **https://edge-gateway.taile58237.ts.net** dans son navigateur ; ou
- installer OpenCode CLI/Desktop et copier `examples/opencode.json` dans `~/.config/opencode/opencode.json`, puis choisir `local/local-coder`.

Aucun token K3s, mot de passe PostgreSQL ou clé `TS_AUTHKEY` ne doit être partagé avec les camarades.

## Mise en route de la cible NixOS

Le cluster final est déployé sur les deux machines NixOS. Les commandes ci-dessous permettent de le reconstruire ou de le réinstaller sur une nouvelle cible.

### 1. Configurer NixOS et K3s

Importer `minipc/configuration.nix` sur le Mini PC et `desktop/configuration.nix` sur le Desktop. Sur le Desktop, renseigner :

```nix
sovereignAI.minipcAddress = "<IP_LAN_DU_MINIPC>";
```

Créer le même token root-only persistant sur les deux machines, sans le passer par le Nix store :

```bash
sudo install -d -m 700 /var/lib/sovereign-ai/secrets
sudo sh -c 'openssl rand -hex 32 > /var/lib/sovereign-ai/secrets/k3s-token'
sudo chmod 600 /var/lib/sovereign-ai/secrets/k3s-token
```

Copier ce fichier de manière sécurisée du Mini PC vers le Desktop. Générer ensuite un `flake.lock` commun avec `nix flake lock` et utiliser le même verrou sur les deux machines.

### 2. Installer le modèle final

Le modèle retenu est [Qwen3 14B Q4_K_M](https://huggingface.co/Qwen/Qwen3-14B-GGUF), environ 9 Go, exposé sous l’alias stable `local-coder`. Son SHA-256 officiel est déjà renseigné dans l’overlay final.

Télécharger directement sur le Desktop :

```bash
sudo MODEL_DIR=/mnt/models-gguf bash scripts/download-final-model.sh
```

Ou télécharger sur le laptop avec `bash scripts/download-final-model.sh`, puis copier `models/final/model.gguf` vers `/mnt/models-gguf/model.gguf` sur le Desktop. L’initContainer vérifiera à nouveau le SHA-256 avant chaque démarrage.

### 3. Importer les images sur le Mini PC

Sur le laptop :

```bash
bash scripts/export-final-images.sh
```

Copier `.tmp/final-images/` sur le Mini PC au même emplacement dans le projet, puis :

```bash
sudo bash scripts/import-final-images.sh
```

Les archives AMD64 et leurs sommes SHA-256 sont vérifiées avant import dans containerd.

### 4. Préparer Tailscale

Dans l’administration Tailscale :

- activer MagicDNS et les certificats HTTPS ;
- intégrer `examples/tailscale-acl.hujson` à la policy du tailnet ;
- ajouter les utilisateurs autorisés à `group:soutenance` ;
- créer une clé d’authentification taguée `tag:ai-harness`, éphémère et réutilisable jusqu’à expiration.

La policy autorise uniquement `group:soutenance` vers `tag:ai-harness:443`. Le PVC `tailscale-state` conserve l’identité du nœud après recréation du pod.

### 5. Déployer et valider

Premier déploiement depuis le Mini PC :

```bash
TS_AUTHKEY="<cle-taguee-ephemere>" bash scripts/deploy-final.sh
```

Les déploiements suivants réutilisent les Secrets existants :

```bash
bash scripts/deploy-final.sh
bash scripts/validate-final.sh
```

Le déploiement affiche l’URL HTTPS Tailscale de la forme `https://edge-gateway.<tailnet>.ts.net`. La validation automatique couvre OpenCode, le streaming, l’audit, les NetworkPolicies et la persistance.

Pour préparer la démonstration agentique :

```bash
bash scripts/prepare-opencode-demo.sh
```

Dans OpenCode, ouvrir `/workspace/soutenance-demo`, choisir **Build** et demander : « Corrige `calculator.js`, puis exécute `node --test` ». Les deux tests doivent passer et les appels doivent apparaître dans `llm_calls`.

## Structure

```text
.
├── deploy/
│   ├── base/                 # 4 namespaces, 5 services, réseau et stockage
│   └── overlays/
│       ├── laptop/           # k3d, CPU et petit modèle
│       └── final/            # GPU AMD, PV local et Tailscale
├── desktop/                  # module NixOS de l’agent GPU
├── minipc/                   # module NixOS du serveur K3s
├── gateway/                  # image du llm-proxy FastAPI
├── opencode/                 # image du harnais OpenCode
├── models/                   # GGUF locaux, ignorés par Git
├── scripts/                  # déploiement et validations reproductibles
└── docs/
```

## Limites prévues

Un seul GPU impose un seul replica `llama-server` et une interruption lors de ses mises à jour. Le stockage local et Tailscale ne fournissent pas de haute disponibilité. Le plan de migration et les preuves restantes sont suivis dans [`docs/PLAN-DE-TRAVAIL.md`](docs/PLAN-DE-TRAVAIL.md).
