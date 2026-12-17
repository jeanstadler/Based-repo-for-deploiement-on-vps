#!/usr/bin/env bash

# Arrête le script à la 1re erreur (-e), sur variable inconnue (-u) ou échec dans un pipe (pipefail)
set -euo pipefail

# Charge tout le script en mémoire avant exécution (évite un bug si git pull modifie deploy.sh)
main() {
  # Se place dans le dossier du script, peu importe d'où il est lancé
  cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  # Vérifie la présence du fichier .env
  if [ ! -f ".env" ]; then
    echo "ERREUR : fichier .env absent." >&2
    exit 1
  fi

  # Refuse de continuer s'il y a des modifications locales non commitées
  if [ -n "$(git status --porcelain)" ]; then
    echo "ERREUR : modifications locales détectées sur le VPS." >&2
    exit 1
  fi

  # Met à jour depuis main sans écraser de travail local
  git pull --ff-only origin main

  # Build avant de relancer : si ça échoue, l'ancienne version continue de tourner
  docker compose build

  # Relance uniquement les containers du projet sans toucher aux volumes (ni à la BDD)
  docker compose up -d --remove-orphans

  # Teste et recharge Nginx pour prendre en compte un changement de default.conf
  docker compose exec -T nginx nginx -t
  docker compose exec -T nginx nginx -s reload

  # Vérifie que l'API répond (15 essais espacés de 2s) sinon affiche les logs et échoue
  APP_URL="http://127.0.0.1:7700/categories"
  READY=false
  for i in $(seq 1 15); do
    if curl -fsS "$APP_URL" > /dev/null; then
      READY=true
      break
    fi
    sleep 2
  done

  if [ "$READY" != true ]; then
    echo "ERREUR : l'API ne répond pas sur $APP_URL." >&2
    docker compose logs --tail=50 api nginx >&2
    exit 1
  fi

  # Supprime les images orphelines sans toucher aux volumes
  docker image prune -f

  echo "Déploiement terminé avec succès."
}

main "$@"
