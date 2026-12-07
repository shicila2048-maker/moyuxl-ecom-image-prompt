#!/usr/bin/env bash
# ============================================================
# moyuxl-ecom-image-prompt 上游同步脚本
#
# 用法:
#   ./sync-upstream.sh                      # 自动跟随 fork 父仓库（作者改名/迁移也会跟随）
#   ./sync-upstream.sh <upstream_url> [branch]   # 手动指定上游
#
# 说明: 需要已安装 git；若安装了 gh 且已登录，会优先用 gh 读取父仓库地址。
# ============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

DEFAULT_UPSTREAM="https://github.com/AlephAITech/moyuxl-ecom-image-prompt.git"
UPSTREAM_URL="${1:-}"
UPSTREAM_BRANCH="${2:-}"
LOCAL_BRANCH="$(git rev-parse --abbrev-ref HEAD)"

# ---------- 解析上游 ----------
if [ -z "$UPSTREAM_URL" ]; then
  UPSTREAM_URL=""
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    REPO_SLUG="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || true)"
    PARENT="$(gh repo view --json parent --jq '.parent.nameWithOwner // empty' 2>/dev/null || true)"
    if [ -n "${PARENT:-}" ]; then
      UPSTREAM_URL="https://github.com/${PARENT}.git"
      echo "上游来源: fork 父仓库（自动跟随）-> $PARENT"
    elif [ -n "${REPO_SLUG:-}" ]; then
      echo "⚠️  未找到 fork 父仓库关联，改用默认地址。"
    fi
  fi
  [ -z "$UPSTREAM_URL" ] && UPSTREAM_URL="$DEFAULT_UPSTREAM"
fi

# ---------- 解析分支 ----------
if [ -z "$UPSTREAM_BRANCH" ]; then
  for b in main master; do
    if git ls-remote --exit-code --heads "$UPSTREAM_URL" "$b" >/dev/null 2>&1; then
      UPSTREAM_BRANCH="$b"; break
    fi
  done
fi
if [ -z "$UPSTREAM_BRANCH" ]; then
  echo "❌ 无法确定上游分支，请手动指定: ./sync-upstream.sh <url> <branch>"
  exit 1
fi

echo "=========================================="
echo "  上游同步 / Upstream Sync"
echo "=========================================="
echo "本地分支: $LOCAL_BRANCH"
echo "上游地址: $UPSTREAM_URL"
echo "上游分支: $UPSTREAM_BRANCH"
echo "=========================================="

# ---------- Fetch ----------
if git remote get-url upstream >/dev/null 2>&1; then
  git remote set-url upstream "$UPSTREAM_URL"
else
  git remote add upstream "$UPSTREAM_URL"
fi

echo ""
echo "[1/3] 正在获取上游更新..."
if ! git fetch --prune upstream "$UPSTREAM_BRANCH"; then
  echo ""
  echo "❌ 无法从上游获取更新。"
  echo "可能原因：作者更换了仓库地址、网络问题、或上游分支名变更。"
  echo ""
  echo "如果作者换了仓库，请用新地址重新运行："
  echo "  ./sync-upstream.sh https://github.com/新作者/新仓库.git"
  exit 1
fi

# ---------- 判断是否需要合并 ----------
if git merge-base --is-ancestor "upstream/$UPSTREAM_BRANCH" HEAD; then
  echo ""
  echo "✅ 已是最新（本仓库已包含上游全部提交）。"
  git --no-pager log -1 --format='   上游最新提交: %h %ad %s' --date=short "upstream/$UPSTREAM_BRANCH"
  exit 0
fi

BEHIND="$(git rev-list --count "HEAD..upstream/$UPSTREAM_BRANCH")"
AHEAD="$(git rev-list --count "upstream/$UPSTREAM_BRANCH..HEAD")"
echo ""
echo "本地领先 $AHEAD 个提交，落后 $BEHIND 个提交。"

# ---------- Merge ----------
echo ""
echo "[2/3] 正在合并上游更新..."
if ! git merge "upstream/$UPSTREAM_BRANCH" --no-edit; then
  echo ""
  echo "⚠️  合并产生冲突，已回滚到同步前状态。请手动合并："
  echo "  git merge upstream/$UPSTREAM_BRANCH"
  echo "  # 解决冲突后"
  echo "  git add <文件> && git commit"
  git merge --abort 2>/dev/null || true
  exit 1
fi

# ---------- Push ----------
echo ""
echo "[3/3] 推送到你的仓库..."
if git push origin "$LOCAL_BRANCH"; then
  echo ""
  echo "✅ 同步完成并已推送。"
  echo "   当前版本: $(python3 -c "import json;print(json.load(open('manifest.json'))['version'])" 2>/dev/null || echo unknown)"
else
  echo ""
  echo "⚠️  本地已合并，但推送失败。请检查权限后手动执行: git push origin $LOCAL_BRANCH"
  exit 1
fi
