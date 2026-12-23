# Decisões

## Repositório novo, com `/k8s` na raiz

Criei um repositório separado para o trabalho e deixei a Unidade 1 intocada. O enunciado exige os objetos do cluster em `/k8s`, e misturar isso com o `docker-compose` da U1 deixaria a entrega confusa. Descartei uma pasta `k8s/` dentro do repositório antigo pelo mesmo motivo.

## Código do jogo como submódulo

O código do professor entra como submódulo em `app/`, apontando para o repositório original. Assim fica provado que o jogo não foi alterado, e o Dockerfile só copia o que o backend e o frontend usam. Descartei copiar o código para o meu repositório, que apagaria a origem.

## Entrada por Gateway API, com NodePort de reserva

A entrada é um `Gateway` com uma `HTTPRoute` para o frontend, atendidos pelo Traefik que já vem no k3s. Escolhi a Gateway API por ser a sucessora do Ingress e usar o controlador que o cluster já tem, sem instalar mais nada. Descartei o Ingress NGINX, aposentado em março de 2026. Mantive o NodePort em outra porta para o jogo continuar acessível se o Gateway falhar. O custo é esperar cerca de 1 minuto pelo Traefik antes de instalar o chart.

## Helm chart, com manifestos gerados como plano B

O chart em `k8s/guess-game` é a fonte única; `scripts/render-manifests.sh` gera o YAML puro em `k8s/manifests/` com `helm template`. Escolhi Helm pelo bônus do enunciado e para parametrizar imagem, senha e HPA sem editar YAML. Mantive os manifestos gerados para quem não tiver Helm instalado, e não os edito à mão para não divergirem do chart.

## Imagens multi-arquitetura

Publiquei as imagens para amd64 e arm64. Desenvolvi numa VM ARM, e a avaliação provavelmente roda em amd64; uma imagem de uma só arquitetura falharia numa das duas.

## NGINX com template e `BACKEND_URL`

O frontend usa `default.conf.template` e a variável `BACKEND_URL`, que o chart aponta para o Service do backend. A U1 usava um `upstream` com o resolvedor do DNS interno do Docker, que não existe no Kubernetes. Aqui o Service já tem um IP estável e o kube-proxy distribui entre os pods, então o NGINX não precisa conhecer as réplicas. Descartei manter o `upstream` da U1 e deixar o endereço fixo na imagem: ficaria preso ao ambiente.

## PostgreSQL em StatefulSet com PVC

O banco é um StatefulSet de 1 réplica com volume em PVC (`local-path` do k3s). Escolhi porque os dados precisam sobreviver à recriação do pod, o que um Deployment com `emptyDir` não garante. O esquema vem de um ConfigMap executado na primeira inicialização, para as réplicas do backend não disputarem o `CREATE TABLE`. Descartei replicação: fica fora do escopo do trabalho.

## HPA sem `replicas` no Deployment

O backend escala de 2 a 5 réplicas por CPU, e o Deployment não declara `replicas` quando o HPA está ligado. Se declarasse, cada `helm upgrade` devolveria a contagem ao valor do chart, brigando com o HPA. Reduzi a janela de redução para 60 s (padrão de 300 s) para a demonstração não esperar cinco minutos.

## Meta de CPU do HPA em 70%

Comecei com 50%, o valor do exemplo da aula, e subi para 70% seguindo a recomendação do professor: com a meta baixa, a faixa de tolerância de 10% do HPA fica mais estreita em pontos de CPU e a contagem de réplicas reage a oscilações pequenas. Com 70% cada pod trabalha mais carregado antes de surgir outro, ao custo de menos folga para picos.

## NetworkPolicy

O Postgres só aceita tráfego do backend e o backend só do frontend. Escolhi isso para que o banco e a API não sejam alcançáveis por qualquer pod do cluster. Não restringi saída (egress), porque os pods precisam do DNS do cluster.

## Nenhum pod como root

Todos os pods rodam com usuário comum e atendem ao perfil `restricted` do Pod Security Standards. Escolhi isso para que uma falha na aplicação não dê acesso de root dentro do contêiner. No NGINX, liberei a porta 80 com um sysctl do próprio pod e montei volumes temporários nas pastas em que ele grava. Descartei trocar para a imagem `nginx-unprivileged`, que exigiria publicar outra imagem e mudar a porta.

## Liveness e readiness com verificações diferentes

A readiness pergunta à aplicação se ela pode atender (`/health`, `/healthz`, `pg_isready`), e a liveness só confere se a porta aceita conexão. Escolhi assim para que uma falha momentânea tire o pod do Service sem reiniciá-lo. O custo é que a liveness não percebe um processo travado que ainda aceita conexão; nesse caso o pod sai do Service pela readiness, mas o reinício é manual.

## Init containers

O backend espera o Postgres com um init container, e o frontend espera o DNS do cluster resolver o Service do backend. Escolhi isso porque o backend conecta ao banco ao iniciar e cai se ele não estiver pronto. Descartei confiar só nos restarts do Kubernetes, que deixariam a primeira subida cheia de `CrashLoopBackOff` e reinícios.

## Falhas que apareceram

**Backend preso no Init.** Os pods do backend não saíam do `wait-for-postgres`. O `pg_isready` sem `-U` usa o usuário do processo, e o UID 10001 do contêiner não existe no `/etc/passwd` da imagem do Postgres, então ele respondia "no attempt" sem tentar conectar. Passei `-U` e `-d` explícitos.

**Frontend reiniciava uma vez.** Na primeira subida o NGINX resolve o nome do backend ao iniciar, e o CoreDNS ainda estava subindo, então o contêiner encerrava e o Kubernetes o reiniciava. Criei o init container `wait-for-dns`, que espera o nome resolver.

**Build amd64 do React passava de 10 minutos.** Na VM ARM, o `npm` do estágio de build rodava emulado para amd64. Fixei o estágio Node em `--platform=$BUILDPLATFORM`: o build roda na arquitetura nativa, e o resultado (HTML e JS) é igual nas duas.

**Upgrade do chart reiniciava todos os pods.** Ao subir o chart para trocar a meta do HPA, o Postgres e os Deployments foram recriados, embora só o HPA tivesse mudado. As labels com a versão do chart (`helm.sh/chart`, `app.kubernetes.io/version`) estavam também no pod template, e o `checksum/secret` era calculado sobre o Secret inteiro, que carrega essas labels. Deixei no pod template só as labels estáveis e passei o checksum a depender apenas da senha. Testei: um `helm upgrade` com versão nova não recria nenhum pod.
