# guess-game-k8s

O jogo de adivinhação da Unidade 1 (backend Flask, frontend React servido pelo NGINX e banco PostgreSQL) reimplementado em Kubernetes, rodando em um cluster k3d, com Helm chart, autoscaling (HPA) no backend e imagens publicadas no Docker Hub.

## Rodar em 4 comandos

Da raiz de uma máquina com Docker, k3d, kubectl e Helm:

```bash
git clone https://github.com/crystyanalencar/guess-game-k8s.git && cd guess-game-k8s
k3d cluster create --config k8s/k3d-cluster.yaml
helm install guess-game k8s/guess-game -n guess-game --create-namespace
kubectl get pods -n guess-game -w      # até tudo Running (1 a 2 min); Ctrl+C para sair
```

Quando todos os pods estiverem `Running` e `Ready`, abra **http://localhost:8080**.

- Não é preciso `--recurse-submodules`: o submódulo `app/` (código do jogo) só serve para construir as imagens. O deploy usa as imagens já publicadas no Docker Hub (`crystyan/guess-backend:1.0.0` e `crystyan/guess-frontend:1.0.0`, multi-arquitetura amd64/arm64), sem rebuild.
- Sem Helm: `kubectl apply -f k8s/manifests/` no lugar do terceiro comando. Os manifestos são gerados a partir do chart e produzem os mesmos objetos.
- Sem o mapeamento de porta do k3d (ou em outro cluster): `kubectl port-forward svc/guess-game-frontend 8080:80 -n guess-game` e abrir http://localhost:8080. O comando fica em primeiro plano; use outro terminal para o resto.
- Porta 8080 da máquina ocupada: edite `ports` em `k8s/k3d-cluster.yaml` (por exemplo, `8081:30080`) antes de criar o cluster e acesse a nova porta; ou use o port-forward em outra porta, `kubectl port-forward svc/guess-game-frontend 8081:80 -n guess-game`. Passar `--port` na linha de comando não substitui a porta do arquivo, soma-se a ela.

### Pré-requisitos (versões testadas)

| Ferramenta | Versão |
|---|---|
| Docker | em execução (necessário ao k3d) |
| k3d | v5.9.0 (usa k3s v1.35.5, fixado em `k8s/k3d-cluster.yaml`) |
| kubectl | v1.35.12 |
| Helm | v4.3.3 |

## Componentes instalados

Tudo no namespace `guess-game`. Os objetos estão em `k8s/guess-game/templates/` (chart) e, já renderizados, em `k8s/manifests/`.

| Objeto | Nome | Papel |
|---|---|---|
| Namespace | `guess-game` | Isola o sistema; criado pelo `--create-namespace` do Helm (ou por `k8s/manifests/00-namespace.yaml`). |
| StatefulSet | `guess-game-postgres` | PostgreSQL 17 (`postgres:17.9-alpine`), 1 réplica. StatefulSet porque o banco precisa de identidade e disco estáveis. |
| PersistentVolumeClaim | `data-guess-game-postgres-0` | 1 Gi para o PGDATA, criado pelo `volumeClaimTemplates`; atendido pela StorageClass `local-path` do k3s. Os dados sobrevivem à recriação do pod. |
| Service (headless) | `guess-game-postgres-headless` | Identidade DNS estável do pod do StatefulSet (`serviceName`). |
| Service (ClusterIP) | `guess-game-postgres` | Endereço usado pelo backend para chegar ao banco (IP virtual estável). |
| Secret | `guess-game-postgres-auth` | Senha do banco, lida pelo Postgres e pelo backend. |
| ConfigMap | `guess-game-postgres-schema` | `01-schema.sql` com a tabela `game`, executado pelo Postgres na primeira inicialização; evita corrida de `CREATE TABLE` entre as réplicas do backend. |
| Deployment | `guess-game-backend` | API Flask (`crystyan/guess-backend:1.0.0`), roda como UID 10001 sem privilégios; 2 a 5 réplicas, controladas pelo HPA. Probes de startup, readiness e liveness em `/health`. |
| Service (ClusterIP) | `guess-game-backend` | Balanceia (kube-proxy) as requisições entre os pods do backend. |
| HorizontalPodAutoscaler | `guess-game-backend` | Escala o backend de 2 a 5 réplicas (detalhes abaixo). |
| PodDisruptionBudget | `guess-game-backend` | Mantém ao menos 1 pod do backend disponível em interrupções voluntárias (drain de nó, por exemplo). |
| Deployment | `guess-game-frontend` | NGINX (`crystyan/guess-frontend:1.0.0`) servindo o build do React e repassando `/api/` ao Service do backend; 2 réplicas. |
| Service (NodePort) | `guess-game-frontend` | Porta 80 do Service, NodePort 30080. O k3d mapeia `localhost:8080` para essa porta. |
| NetworkPolicy | `guess-game-postgres` | O Postgres só recebe tráfego (porta 5432) dos pods do backend. |
| NetworkPolicy | `guess-game-backend` | O backend só recebe tráfego (porta 5000) dos pods do frontend. |
| Init container | `wait-for-postgres` (no backend) | Espera o Postgres aceitar conexões antes de o backend iniciar; o backend conecta ao banco na inicialização e cai se ele não estiver pronto. |
| Init container | `wait-for-dns` (no frontend) | Espera o DNS do cluster resolver o Service do backend; o NGINX resolve esse nome ao iniciar e encerra se ele não existir. |

O cluster k3d (`k8s/k3d-cluster.yaml`) tem 1 nó server, mapeia `8080:30080` e desliga o Traefik (o acesso é por NodePort, não há Ingress). O metrics-server, usado pelo HPA, já vem no k3s.

### Fluxo de uma requisição

```mermaid
flowchart LR
    N[Navegador] -->|localhost:8080| K[k3d: porta do nó 30080]
    K --> SF[Service guess-game-frontend<br/>NodePort]
    SF --> F[Pods NGINX x2<br/>React + proxy /api]
    F -->|/api/| SB[Service guess-game-backend<br/>ClusterIP]
    SB -->|kube-proxy balanceia| B[Pods Flask<br/>HPA: 2 a 5]
    B --> SP[Service guess-game-postgres]
    SP --> P[StatefulSet postgres]
    P --> V[(PVC local-path)]
```

## Autoscaling (HPA)

O HPA do backend usa CPU como métrica: alvo de 50% de utilização sobre o request de 100m de CPU de cada pod, entre 2 e 5 réplicas. Na redução há uma janela de estabilização de 60 s (o padrão do Kubernetes é 300 s). O Deployment do backend não declara `replicas` quando o HPA está ligado, para que o HPA seja o único dono da contagem.

Para testar, em dois terminais:

Terminal 1, acompanhar o HPA:

```bash
kubectl get hpa -n guess-game -w
```

Terminal 2, gerar carga por 180 s (16 threads chamando `/api/health` pelo Service do frontend):

```bash
kubectl run load-generator -n guess-game --image=crystyan/guess-backend:1.0.0 --restart=Never --command -- timeout 180 python -c "import threading,urllib.request as u; f=lambda: [u.urlopen('http://guess-game-frontend/api/health',timeout=5).read() for _ in iter(int,1)]; [threading.Thread(target=f,daemon=True).start() for _ in range(16)]; threading.Event().wait()"
```

A carga passa pelo frontend porque a NetworkPolicy do backend só aceita tráfego vindo dos pods do frontend; um pod avulso não alcançaria o Service do backend diretamente. Também é por esse caminho que o tráfego real chega ao backend.

Resultado observado: CPU de 1% para 244% do request e réplicas de 2 para 5 em cerca de 40 s, com a carga distribuída entre os pods (cerca de 90 a 120m cada). Para encerrar a carga antes dos 180 s:

```bash
kubectl delete pod load-generator -n guess-game
```

Sem carga, o HPA volta a 2 réplicas em cerca de 1 a 2 minutos.

## Atualização de versão

A imagem de cada componente é parametrizada no chart. Trocar a tag dispara um rolling update:

```bash
helm upgrade guess-game k8s/guess-game -n guess-game --set backend.image.tag=X
helm upgrade guess-game k8s/guess-game -n guess-game --set frontend.image.tag=X
helm upgrade guess-game k8s/guess-game -n guess-game --set postgres.image.tag=X
```

`X` é uma tag que exista no Docker Hub (para backend e frontend, a gerada por `scripts/build-images.sh`, veja abaixo). Se a senha do banco foi personalizada na instalação, repita o mesmo `--set postgres.auth.password=...` no upgrade. No Postgres, troque só patch ou minor dentro da versão 17; mudar de versão major exige dump e restore.

Histórico e rollback:

```bash
helm history guess-game -n guess-game
helm rollback guess-game <revisão> -n guess-game
```

Sem Helm: edite a tag em `k8s/guess-game/values.yaml`, regenere os manifestos com `scripts/render-manifests.sh` (exige Helm na máquina que gera) e aplique de novo com `kubectl apply -f k8s/manifests/`; ou, em um cluster já em execução, `kubectl set image deployment/guess-game-backend backend=crystyan/guess-backend:X -n guess-game`.

## Senha do banco

O chart traz uma senha de desenvolvimento (`postgres.auth.password` em `values.yaml`). Para definir outra na instalação:

```bash
helm install guess-game k8s/guess-game -n guess-game --create-namespace --set postgres.auth.password=<senha>
```

A senha deve começar por letra e ter só letras, números, `-` e `_`, e não pode ser `true`, `false`, `null`, `NaN` nem `Infinity`: o backend monta a URL de conexão sem escapar a senha, e o Flask lê as variáveis `FLASK_*` como JSON (`1e5` viraria o número 100000.0). O chart recusa o que não cumprir isso. Trocar a senha depois da primeira instalação não altera o banco já inicializado (o PGDATA existente prevalece); defina a senha já na primeira instalação.

## Construir as imagens (só para quem mantém)

Quem apenas executa o sistema não precisa desta seção. O código do jogo vem do submódulo `app/` (repositório do professor, sem alterações), e os Dockerfiles ficam em `docker/`.

```bash
git submodule update --init
docker run --privileged --rm tonistiigi/binfmt --install all    # emulação da outra arquitetura, em máquina de uma só
docker login
scripts/build-images.sh <usuario-docker-hub> <tag>
```

O script constrói e publica backend e frontend para `linux/amd64` e `linux/arm64`. Dois detalhes dos Dockerfiles:

- Frontend: o estágio Node usa `--platform=$BUILDPLATFORM`, ou seja, roda o `npm` na arquitetura de quem constrói; o resultado (HTML e JS) é igual nas duas arquiteturas.
- Backend: `docker/backend/constraints.txt` fixa todas as versões das dependências, pois o `requirements.txt` do jogo deixa pacotes do OpenTelemetry sem versão.

## Limitações conhecidas

- O backend (código do professor, não alterado) mantém uma conexão única com o banco e não reconecta se o pod do Postgres for recriado. Depois de recriar o Postgres, reinicie o backend:

  ```bash
  kubectl rollout restart deploy/guess-game-backend -n guess-game
  ```

- O backend imprime a configuração do Flask ao iniciar (`print(app.config)` em `create_app()`), e isso inclui a senha do banco: ela aparece em `kubectl logs` dos pods do backend. Como o código do jogo não é alterado, a mitigação é restringir quem tem permissão de ler logs no namespace (RBAC) e usar a senha de desenvolvimento só em ambiente de estudo.
- A imagem oficial do NGINX roda o processo master como root para escutar na porta 80; por isso o pod do frontend não usa `runAsNonRoot` (mantém `allowPrivilegeEscalation: false` e o seccomp padrão). O backend roda como UID 10001 sem capabilities.

## Remover

```bash
helm uninstall guess-game -n guess-game
kubectl delete pvc -n guess-game --all     # apaga os dados do banco; o PVC do StatefulSet não sai com o uninstall
k3d cluster delete guess-game
```

## Evidências

Prints da execução, em `docs/evidencias/`:

<!--
01-jogo.png: o jogo funcionando no navegador, em http://localhost:8080
02-recursos.png: saída de kubectl get pods,svc,hpa,pvc -n guess-game
03-hpa-escalando.png: kubectl get hpa -w com a carga ligada, réplicas subindo até 5
04-hpa-reduzindo.png: kubectl get hpa -w depois de parar a carga, réplicas voltando a 2
-->

As decisões de projeto, com as falhas encontradas no caminho, estão em [docs/decisoes.md](docs/decisoes.md).

## Estrutura do repositório

```
.
├── k8s/                        # tudo o que é aplicado no cluster (exigido pelo enunciado)
│   ├── k3d-cluster.yaml        # cluster k3d: 1 nó, porta 8080 -> NodePort 30080, sem Traefik
│   ├── guess-game/             # Helm chart
│   │   ├── Chart.yaml
│   │   ├── values.yaml         # imagens, recursos, HPA, senha, NodePort
│   │   └── templates/          # Deployments, StatefulSet, Services, HPA, PDB, NetworkPolicies...
│   └── manifests/              # YAML puro gerado do chart (alternativa sem Helm)
├── docker/                     # Dockerfiles do backend e do frontend, template do NGINX
├── scripts/
│   ├── build-images.sh         # constrói e publica as imagens multi-arquitetura
│   └── render-manifests.sh     # regenera k8s/manifests/ a partir do chart
├── docs/
│   └── decisoes.md
└── app/                        # submódulo: código do jogo (repositório do professor, intocado)
```
