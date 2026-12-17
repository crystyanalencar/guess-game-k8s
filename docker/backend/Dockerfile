# syntax=docker/dockerfile:1

# Backend Flask do jogo. Contexto do build: a raiz do repositório (o código vem do submódulo app/).
#   docker buildx build -f docker/backend/Dockerfile .

ARG PYTHON_VERSION=3.12.16-slim

FROM python:${PYTHON_VERSION}
# Logs do Python saem na hora no kubectl logs (sem buffer de stdout).
ENV PYTHONUNBUFFERED=1
WORKDIR /app

COPY app/requirements.txt docker/backend/constraints.txt ./
RUN pip install --no-cache-dir -r requirements.txt -c constraints.txt

# Só o que o backend usa, em lista explícita.
COPY app/run.py ./
COPY app/guess/ ./guess/
COPY app/repository/ ./repository/

# UID numérico: o securityContext do Kubernetes (runAsNonRoot) só valida usuário numérico.
RUN useradd --system --uid 10001 --no-create-home app
USER 10001

ENV FLASK_APP=run.py
EXPOSE 5000
CMD ["flask", "run", "--host=0.0.0.0", "--port=5000"]
