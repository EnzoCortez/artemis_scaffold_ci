# Imagen de la aplicacion Artemis (Django + Waitress) para Kubernetes
FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DB_ENGINE=sqlite \
    DEBUG=False

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY artemis_project ./artemis_project
COPY ioc_manager ./ioc_manager
COPY staticfiles ./staticfiles
COPY static ./static
COPY manage.py docker-entrypoint.sh ./

RUN chmod +x docker-entrypoint.sh \
    && useradd --create-home --uid 1000 artemis \
    && chown -R artemis /app
USER artemis

EXPOSE 8000
ENTRYPOINT ["./docker-entrypoint.sh"]
