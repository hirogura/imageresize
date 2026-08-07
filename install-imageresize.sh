#!/usr/bin/env bash
# =============================================================================
#  Image Resize Service — インストールスクリプト
#
#  GitHub (https://github.com/hirogura/imageresize) から
#  アプリケーション本体を取得してインストールします。
#   - 監視フォルダ内の画像(jpg/jpeg/png)をリサイズして出力フォルダに保存
#   - 出力先フォルダは自由に指定可能（デフォルト: /opt/lxd-data/images-resize）
#   - Web UI の「保存して適用」で監視を開始
#
#  使い方:
#    curl -sSL https://raw.githubusercontent.com/hirogura/imageresize/main/install-imageresize.sh | sudo bash
#    または
#    sudo bash install-imageresize.sh
#
#  アンインストール:
#    sudo bash install-imageresize.sh --uninstall
# =============================================================================
set -euo pipefail

INSTALL_DIR="/opt/image-resize"
SERVICE_NAME="image-resize"
GIT_URL="https://github.com/hirogura/imageresize.git"
GIT_BRANCH="main"
PORT=3324

info()  { echo -e "\033[1;34m[INFO]\033[0m  $*"; }
ok()    { echo -e "\033[1;32m[ OK ]\033[0m  $*"; }
warn()  { echo -e "\033[1;33m[WARN]\033[0m  $*"; }
die()   { echo -e "\033[1;31m[ERR ]\033[0m  $*" >&2; exit 1; }

SUDO_CMD=""
if [[ $EUID -ne 0 ]]; then
  SUDO_CMD="sudo"
fi

# ── アンインストール ──────────────────────────────────────────────────────────
uninstall() {
  info "サービスを停止・無効化..."
  ${SUDO_CMD} systemctl stop "${SERVICE_NAME}" >/dev/null 2>&1 || true
  ${SUDO_CMD} systemctl disable "${SERVICE_NAME}" >/dev/null 2>&1 || true
  info "systemd ユニットファイルを削除..."
  ${SUDO_CMD} rm -f "/etc/systemd/system/${SERVICE_NAME}.service"
  ${SUDO_CMD} systemctl daemon-reload
  info "インストールディレクトリを削除: ${INSTALL_DIR}"
  ${SUDO_CMD} rm -rf "${INSTALL_DIR}"
  ok "アンインストール完了"
  echo ""
  echo "  ※ 監視フォルダ / 出力フォルダ内の画像ファイルは削除されません。"
  echo "    必要に応じて手動で削除してください。"
  exit 0
}

if [[ "${1:-}" == "--uninstall" || "${1:-}" == "-u" ]]; then
  uninstall
fi

# ── 前提チェック ───────────────────────────────────────────────────────────────
info "前提確認..."
command -v python3 >/dev/null 2>&1 || die "python3 が見つかりません"
command -v git >/dev/null 2>&1 || die "git が見つかりません"

TS_AVAILABLE=false
if command -v tailscale >/dev/null 2>&1 && tailscale status >/dev/null 2>&1; then
  TS_AVAILABLE=true
  TS_HOSTNAME=$(tailscale status --json \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['Self']['DNSName'].rstrip('.'))" \
    2>/dev/null) || TS_AVAILABLE=false
  TS_IP=$(tailscale ip -4 2>/dev/null | head -1) || true
fi
ok "前提 OK"

# ── アプリケーション取得 (GitHub) ──────────────────────────────────────────────
info "GitHub からアプリケーションを取得..."
mkdir -p "${INSTALL_DIR}"
if [[ -d "${INSTALL_DIR}/.git" ]]; then
  info "既存リポジトリを更新..."
  git -C "${INSTALL_DIR}" fetch origin || die "git fetch に失敗しました"
  git -C "${INSTALL_DIR}" reset --hard "origin/${GIT_BRANCH}" || die "リポジトリの更新に失敗しました"
  ok "リポジトリを更新しました"
else
  TMP_CLONE=$(mktemp -d)
  trap 'rm -rf "${TMP_CLONE}"' EXIT
  git clone --depth 1 --branch "${GIT_BRANCH}" "${GIT_URL}" "${TMP_CLONE}/repo" \
    || die "git clone に失敗しました: ${GIT_URL}"
  cp -a "${TMP_CLONE}/repo/." "${INSTALL_DIR}/"
  rm -rf "${TMP_CLONE}"
  trap - EXIT
  ok "リポジトリをクローンしました"
fi

# ── venv 作成 & 依存パッケージインストール ────────────────────────────────────
info "Python venv を作成..."

if [[ -d "${INSTALL_DIR}/venv" ]]; then
  if ! "${INSTALL_DIR}/venv/bin/python" -c "import sys; print(sys.version)" >/dev/null 2>&1; then
    warn "既存のvenvが壊れています。削除して再作成します..."
    rm -rf "${INSTALL_DIR}/venv"
  fi
fi

VENV_OK=false
if [[ ! -d "${INSTALL_DIR}/venv" ]]; then
  TMPDIR_VENV=$(mktemp -d)
  if python3 -m venv "${TMPDIR_VENV}/test" 2>/dev/null && "${TMPDIR_VENV}/test/bin/python" -c "import sys; print(sys.version)" >/dev/null 2>&1; then
    VENV_OK=true
    rm -rf "${TMPDIR_VENV}"
  else
    rm -rf "${TMPDIR_VENV}"
  fi
fi

if [[ ! -d "${INSTALL_DIR}/venv" ]]; then
  if [[ "${VENV_OK}" == "false" ]]; then
    warn "venv が利用できません。python3-venv をインストールします..."
    PYVER=$(python3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')" 2>/dev/null)
    ${SUDO_CMD} apt-get update -qq 2>/dev/null
    ${SUDO_CMD} apt-get install -y -qq "python3.${PYVER}-venv" 2>/dev/null || \
    ${SUDO_CMD} apt-get install -y -qq python3-venv 2>/dev/null || \
    die "python3-venv のインストールに失敗しました。手動でインストールしてください: sudo apt install python3-venv"
    TMPDIR_VENV=$(mktemp -d)
    if python3 -m venv "${TMPDIR_VENV}/test" 2>/dev/null && "${TMPDIR_VENV}/test/bin/python" -c "import sys; print(sys.version)" >/dev/null 2>&1; then
      VENV_OK=true
    fi
    rm -rf "${TMPDIR_VENV}"
  fi

  if [[ "${VENV_OK}" == "true" ]]; then
    python3 -m venv "${INSTALL_DIR}/venv" || die "venv の作成に失敗しました"
  else
    die "venv の作成に失敗しました。手動でインストールしてください: sudo apt install python3-venv"
  fi
fi

if ! "${INSTALL_DIR}/venv/bin/python" -c "import sys; print(sys.version)" >/dev/null 2>&1; then
  die "venv の作成に失敗しました。手動でインストールしてください: sudo apt install python3-venv"
fi
ok "venv 作成完了 ($("${INSTALL_DIR}/venv/bin/python" -c "import sys; print(sys.version)"))"

info "依存パッケージを確認..."
PIP="${INSTALL_DIR}/venv/bin/pip"
PYTHON="${INSTALL_DIR}/venv/bin/python"
for pkg in Pillow watchdog flask; do
  if "${PYTHON}" -c "import importlib.metadata; importlib.metadata.version('${pkg}')" >/dev/null 2>&1; then
    ok "${pkg} は既にインストール済みです（スキップ）"
  else
    info "${pkg} をインストール..."
    "${PIP}" install --quiet "${pkg}" || die "${pkg} のインストールに失敗しました"
    ok "${pkg} インストール完了"
  fi
done

# ── config.json 生成（存在しない場合のみ） ─────────────────────────────────────
if [[ ! -f "${INSTALL_DIR}/config.json" ]]; then
  info "config.json を作成..."
  cp "${INSTALL_DIR}/config.example.json" "${INSTALL_DIR}/config.json"
fi
ok "config.json 確認完了 (${INSTALL_DIR}/config.json)"

# ── systemd ユニットファイル生成 ───────────────────────────────────────────────
info "systemd ユニットファイルを生成..."
cat > "/etc/systemd/system/${SERVICE_NAME}.service" << EOF
[Unit]
Description=Image Resize Service
After=network.target

[Service]
Type=simple
ExecStart=${INSTALL_DIR}/venv/bin/python ${INSTALL_DIR}/app.py
WorkingDirectory=${INSTALL_DIR}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
ok "systemd ユニットファイル生成完了"

# ── サービス起動 ──────────────────────────────────────────────────────────────
info "サービスを起動..."
systemctl daemon-reload
systemctl enable "${SERVICE_NAME}"
systemctl restart "${SERVICE_NAME}"
for i in $(seq 1 10); do
  if curl -s --max-time 1 "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
if curl -s --max-time 1 "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
  ok "サービス起動完了"
else
  die "サービスの起動に失敗しました。journalctl -u ${SERVICE_NAME} -n 20 で確認してください"
fi

# ── 完了サマリー ──────────────────────────────────────────────────────────────
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
ok "セットアップ完了！"
echo ""
if [[ "${TS_AVAILABLE}" == "true" ]]; then
  echo "  Web UI : http://${TS_IP}:${PORT}"
  echo "  Web UI : http://${TS_HOSTNAME%%.*}:${PORT}  (MagicDNS)"
else
  echo "  Web UI : http://127.0.0.1:${PORT}"
fi
echo "  インストール先: ${INSTALL_DIR}"
echo "  設定ファイル: ${INSTALL_DIR}/config.json"
echo ""
echo "  ▶ Web UI にアクセスして設定を確認し、「保存して適用」で監視を開始してください。"
echo ""
echo "  管理コマンド:"
echo "    systemctl status ${SERVICE_NAME}"
echo "    systemctl restart ${SERVICE_NAME}"
echo "    journalctl -u ${SERVICE_NAME} -f"
echo "  アンインストール:"
echo "    sudo bash ${INSTALL_DIR}/install-imageresize.sh --uninstall"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
