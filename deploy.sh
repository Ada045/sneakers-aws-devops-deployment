#!/usr/bin/env bash
# Runs on the server. Usage: deploy.sh IMAGE
set -euo pipefail

IMAGE=$1
NAME=sneakers-webapp

cd /home/ubuntu/sneakers-app
[ -f .env ] || { echo "No .env file in $PWD"; exit 1; }

start() {
  docker rm -f "$NAME" >/dev/null 2>&1 || true
    docker run -d --name "$NAME" --restart unless-stopped -p 127.0.0.1:5000:5000 --env-file .env \
    --log-driver awslogs \
    --log-opt awslogs-region=eu-west-2 \
    --log-opt awslogs-group=/3app-server/sneakers \
    --log-opt tag='{{.Name}}' \
    --log-opt mode=non-blocking \
    "$1"
}

healthy() {
  for _ in {1..12}; do
    sleep 5
    if curl -fs -o /dev/null http://127.0.0.1:5000/ &&
       [[ "$(docker logs "$NAME" 2>&1)" == *"MongoDB Connected"* ]]; then
      return 0
    fi
  done
  return 1
}

aws ecr get-login-password --region eu-west-2 | docker login --username AWS --password-stdin "${IMAGE%%/*}"
docker pull -q "$IMAGE"

OLD=$(docker ps --filter "name=^$NAME$" --format '{{.Image}}')

if start "$IMAGE" && healthy; then
  echo "Deployed $IMAGE"
  docker images "${IMAGE%:*}" --format '{{.Repository}}:{{.Tag}}' | grep -vxF "$IMAGE" | xargs -r docker rmi || true
  exit 0
fi

echo "Deploy failed. Last logs:"
docker logs --tail 30 "$NAME" || true

if [ -n "$OLD" ]; then
  echo "Going back to $OLD"
  start "$OLD"
else
  docker stop "$NAME" || true
fi
exit 1
