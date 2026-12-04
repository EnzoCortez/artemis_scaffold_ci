#!/bin/sh
set -e
# Crea el esquema de la base SQLite local del Pod (modo demo; produccion usa SQL Server)
python manage.py migrate --run-syncdb --noinput
exec waitress-serve --listen=0.0.0.0:8000 --threads=8 artemis_project.wsgi:application
