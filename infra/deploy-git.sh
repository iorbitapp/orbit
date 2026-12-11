#!/usr/bin/env bash
# Orbit 服务器 Git 版本化部署脚本（在服务器上以 root 执行）
#
# ⚠️ 重要：本脚本必须安装到 git 仓库之外（如 /usr/local/bin/orbit-deploy）再执行。
# 原因：回滚到旧版本（如 v1.0.1 尚无本脚本）时，仓库内的脚本会随 checkout 消失，
# 导致无法再切回新版本。服务器上的权威副本是 /usr/local/bin/orbit-deploy。
#
# 首次部署：orbit-deploy init
# 日常更新：orbit-deploy update [tag|branch]
# 回滚版本：orbit-deploy rollback <tag>
# 查看状态：orbit-deploy status
set -euo pipefail

REPO="git@github.com:iorbitapp/orbit.git"
SRC_DIR="${ORBIT_SRC:-/opt/orbit-src}"       # git 仓库（代码来源）
RUNTIME_DIR="${ORBIT_DIR:-/opt/orbit}"        # 运行目录（保留 .env.server 与数据卷）
ENV_FILE="$RUNTIME_DIR/infra/.env.server"
ACTION="${1:-update}"
REF="${2:-main}"

log() { echo "[$(date +'%F %T')] $*"; }

ensure_deps() {
  command -v docker >/dev/null 2>&1 || { echo "Docker 未安装" >&2; exit 1; }
  docker compose version >/dev/null 2>&1 || { echo "需要 Docker Compose v2" >&2; exit 1; }
  command -v git >/dev/null 2>&1 || { echo "Git 未安装" >&2; exit 1; }
}

gen_env() {
  mkdir -p "$RUNTIME_DIR/infra"
  if [ ! -f "$ENV_FILE" ]; then
    {
      echo "ORBIT_DB_PASSWORD=$(openssl rand -hex 16)"
      echo "ORBIT_ADMIN_TOKEN=$(openssl rand -hex 24)"
      echo "ORBIT_IDENTITY_HASH_KEY=$(openssl rand -hex 32)"
    } > "$ENV_FILE"
    chmod 600 "$ENV_FILE"
    log "已生成 $ENV_FILE"
  else
    log "保留现有 $ENV_FILE（密钥不变）"
  fi
}

# 把 git 仓库里的 backend/infra 同步到运行目录（保留 .env.server 与数据卷）
sync_code() {
  mkdir -p "$RUNTIME_DIR"
  rsync -a --delete \
    --exclude='.env.server' \
    --exclude='.git' \
    "$SRC_DIR/backend/" "$RUNTIME_DIR/backend/"
  rsync -a --delete \
    --exclude='.env.server' \
    --exclude='*.log' \
    "$SRC_DIR/infra/" "$RUNTIME_DIR/infra/"
  log "代码已同步到 $RUNTIME_DIR"
}

start_stack() {
  cd "$RUNTIME_DIR/infra"
  docker compose --env-file .env.server -f docker-compose.server.yml up -d --build
  log "容器已重建"
}

healthcheck() {
  cd "$RUNTIME_DIR/infra"
  for i in $(seq 1 40); do
    if curl -fsS http://127.0.0.1:8000/api/v1/health >/dev/null 2>&1; then
      log "健康检查通过"
      curl -fsS http://127.0.0.1:8000/api/v1/health && echo
      return 0
    fi
    sleep 2
  done
  log "健康检查超时，最近日志：" >&2
  docker compose -f docker-compose.server.yml logs --tail=50 >&2
  exit 1
}

show_version() {
  if [ -d "$SRC_DIR/.git" ]; then
    log "当前部署版本：$(git -C "$SRC_DIR" describe --tags --always 2>/dev/null) ($(git -C "$SRC_DIR" rev-parse --short HEAD))"
  fi
}

case "$ACTION" in
  init)
    ensure_deps
    if [ -d "$SRC_DIR/.git" ]; then
      log "仓库已存在，跳过 clone"
    else
      log "首次克隆仓库到 $SRC_DIR"
      git clone "$REPO" "$SRC_DIR"
    fi
    gen_env
    sync_code
    start_stack
    healthcheck
    show_version
    ;;
  update)
    ensure_deps
    log "拉取并切换到 $REF"
    git -C "$SRC_DIR" fetch --all --tags --prune
    git -C "$SRC_DIR" checkout -f "$REF"
    git -C "$SRC_DIR" pull --ff-only 2>/dev/null || true
    gen_env
    sync_code
    start_stack
    healthcheck
    show_version
    ;;
  rollback)
    if [ -z "$2" ]; then echo "用法：$0 rollback <tag>" >&2; exit 1; fi
    ensure_deps
    log "回滚到 $REF"
    git -C "$SRC_DIR" fetch --all --tags
    git -C "$SRC_DIR" checkout -f "$REF"
    gen_env
    sync_code
    start_stack
    healthcheck
    show_version
    ;;
  status)
    show_version
    cd "$RUNTIME_DIR/infra" && docker compose -f docker-compose.server.yml ps
    ;;
  *)
    echo "用法：$0 {init|update [ref]|rollback <tag>|status}" >&2
    exit 1
    ;;
esac
