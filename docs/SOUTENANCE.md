# Protocole de validation et démonstration live

## 1. Conducteur de 20 minutes

### Présentation — 4 minutes

Présenter le besoin : un harnais OpenCode et un modèle exécutés localement, accessibles uniquement par un réseau privé. Montrer le schéma des quatre namespaces et cinq Services, puis les deux réseaux WireGuard : tailnet et inter-nœuds K3s.

Expliquer les quatre stockages, le placement GPU par label/taint et la vérification SHA-256. Le proxy est stateless et scalable ; le LLM reste à un replica avec un seul GPU.

### Preuves Kubernetes — 5 minutes

```bash
kubectl get nodes -o wide
kubectl get pods -A -o wide
for namespace in edge-vpn ai-harness data-store llm-core; do
  kubectl get svc -n "$namespace"
done
kubectl get pvc -A
kubectl get networkpolicy -A
```

Faire remarquer le LLM sur le Desktop, les autres charges sur le Mini PC et les deux replicas du proxy. Montrer la matrice de flux plutôt que lire tout le YAML.

### Démonstration OpenCode — 6 minutes

Depuis une machine autorisée `group:soutenance`, ouvrir l’URL HTTPS privée du `edge-gateway`. Dans OpenCode, ouvrir le projet `/workspace/soutenance-demo` préparé par `bash scripts/prepare-opencode-demo.sh`. Utiliser **Build** avec le modèle final pour la tâche de code ; sur laptop, utiliser **Chat** pour le simple contrôle du dialogue. Demander : « Corrige `calculator.js`, puis exécute `node --test` ».

Pendant l’exécution :

```bash
kubectl logs -n ai-harness deployment/llm-proxy --tail=30
kubectl logs -n llm-core deployment/llama-server --tail=30
kubectl exec -n data-store statefulset/audit-db -- \
  psql -U audit_user -d audit -c \
  "SELECT model, latency_ms, status_code, prompt_tokens, completion_tokens FROM llm_calls ORDER BY id DESC LIMIT 5;"
```

Sur le Desktop, montrer `rocm-smi` ou les logs Vulkan selon le backend retenu.

### Résilience et conclusion — 5 minutes

```bash
PROXY_POD="$(kubectl get pods -n ai-harness -l app=llm-proxy -o jsonpath='{.items[0].metadata.name}')"
kubectl delete pod -n ai-harness "$PROXY_POD" --wait=false
kubectl rollout status -n ai-harness deployment/llm-proxy
```

Expliquer que le second replica absorbe les requêtes pendant la recréation. Conclure avec les limites : un GPU, stockage local, dépendance au réseau privé et qualité liée au modèle choisi.

## 2. Contrôle d’accès Tailscale

- Une machine de `group:soutenance` ouvre l’URL : accès attendu.
- Une machine ou un téléphone hors groupe tente la même URL : échec attendu.
- Aucun `NodePort`, `LoadBalancer` ou port public ne doit être ouvert.

La clé `TS_AUTHKEY` ne doit pas apparaître à l’écran. Utiliser une clé éphémère et révocable.

## 3. Preuves d’étanchéité

Sur le laptop ou la cible :

```bash
bash scripts/test-network-policies.sh
```

Le script prouve les flux autorisés du proxy, le blocage d’Internet pour OpenCode, l’impossibilité de joindre directement `llama-svc` et l’absence d’egress dans `llm-core`/`data-store`.

Vérification manuelle complémentaire depuis OpenCode :

```bash
kubectl exec -n ai-harness deployment/opencode -- node -e \
  'fetch("http://llama-svc.llm-core.svc.cluster.local:8000/health", {signal: AbortSignal.timeout(3000)}).then(() => process.exit(1)).catch(() => console.log("CONTOURNEMENT_BLOQUE"))'
```

## 4. Intégrité, stockage et cycle de vie

### Modèle

```bash
kubectl logs -n llm-core deployment/llama-server -c verify-model-integrity
```

Résultat attendu : `/models/model.gguf: OK` ou `model.gguf: OK` selon le chemin affiché par BusyBox.

### PostgreSQL

```bash
bash scripts/smoke-test.sh
bash scripts/test-persistence.sh
```

Le comptage des lignes `llm_calls` doit être identique après suppression et recréation d’`audit-db-0`.

### Rolling update et rollback du proxy

Préparer une modification mineure de configuration ou d’image, puis :

```bash
kubectl rollout status -n ai-harness deployment/llm-proxy
kubectl rollout history -n ai-harness deployment/llm-proxy
kubectl rollout undo -n ai-harness deployment/llm-proxy
```

Ne pas lancer de rolling update du LLM pendant la démonstration : sa stratégie `Recreate` interrompt volontairement l’unique inférence.

## 5. Préparation et secours

- Tous les nœuds et pods `Ready`, modèle chargé et images préchargées.
- GGUF déjà présent sur `/mnt/models-gguf`, aucun téléchargement volumineux pendant le live.
- ACL Tailscale et tâche OpenCode répétées depuis un réseau externe.
- Liaison Ethernet dédiée entre Mini PC et Desktop si possible.
- Partage de connexion mobile en secours pour Tailscale/DERP.
- Vidéo complète, captures des preuves et exports des manifests disponibles hors ligne.
- Aucun secret, token ou prompt sensible visible dans les logs ou les slides.
