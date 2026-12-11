#!/usr/bin/env bash
# Orbit 联调服务器一键部署脚本（在服务器上以 root 执行）
# 用法：bash deploy-server.sh
set -euo pipefail

APP_DIR="${ORBIT_DIR:-/opt/orbit}"

echo "==> 1/6 安装 Docker"
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | sh
fi
if ! docker compose version >/dev/null 2>&1; then
  echo "需要 Docker Compose v2，请安装 docker-compose-plugin" >&2
  exit 1
fi

echo "==> 2/6 准备目录"
mkdir -p "$APP_DIR"

echo "==> 3/6 生成生产 .env（仅首次，之后保留）"
ENV_FILE="$APP_DIR/infra/.env.server"
if [ ! -f "$ENV_FILE" ]; then
  {
    echo "ORBIT_DB_PASSWORD=$(openssl rand -hex 16)"
    echo "ORBIT_ADMIN_TOKEN=$(openssl rand -hex 24)"
    echo "ORBIT_IDENTITY_HASH_KEY=$(openssl rand -hex 32)"
  } > "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  echo "已生成 $ENV_FILE（请妥善保管）"
fi

echo "==> 4/6 启动服务"
cd "$APP_DIR/infra"
docker compose --env-file .env.server -f docker-compose.server.yml up -d --build

echo "==> 5/6 等待健康检查"
for i in $(seq 1 30); do
  if curl -fsS http://127.0.0.1:8000/api/v1/health >/dev/null 2>&1; then
    echo "后端已就绪"
    break
  fi
  if [ "$i" -eq 30 ]; then
    echo "健康检查超时，查看日志：" >&2
    docker compose -f docker-compose.server.yml logs --tail=50 >&2
    exit 1
  fi
  sleep 2
done

echo "==> 6/6 状态"
docker compose -f docker-compose.server.yml ps
curl -fsS http://127.0.0.1:8000/api/v1/health && echo
