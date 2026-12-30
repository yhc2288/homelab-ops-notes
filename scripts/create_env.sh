#!/bin/bash
# 创建研发测试容器环境（模拟 IT 资源交付）
NAME=${1:-test-env}
IMAGE=${2:-ubuntu:22.04}
PORT=${3:-2222}

docker run -d --name "$NAME" \
  -p "${PORT}:22" \
  -v /srv/nfs/share:/mnt/share \
  --restart unless-stopped \
  "$IMAGE" sleep infinity

echo "Container $NAME created. Exec: docker exec -it $NAME bash"
