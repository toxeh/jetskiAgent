#!/bin/bash
#
# Патч Antigravity: отключение глобальной синхронизации выбора модели между окнами.
#
# Проблема:
#   Выбор модели в дропдауне Agent-окна синхронизируется через USS (Unified State Sync)
#   между всеми окнами Antigravity. Синхронизация идёт на двух уровнях:
#     1. workbench.desktop.main.js — метод Gb() подписывается на USS и вызывает setSelectedModel
#     2. jetskiAgent/main.js — функция Rln обновляет React-дропдаун при получении USS-события
#
# Что делает патч:
#   Заnoop'ивает оба приёмника синхронизации (Gb и Rln).
#   После патча выбор модели в каждом окне независимый.
#   Отправка сообщений работает корректно — модель берётся из React state дропдауна.
#
# Использование:
#   ./patch-model-selector.sh          — применить патч
#   ./patch-model-selector.sh --check  — проверить статус
#   ./patch-model-selector.sh --revert — откатить из бэкапа
#
# После обновления Antigravity патч нужно применить заново.
#

set -euo pipefail

APP_DIR="/Applications/Antigravity.app/Contents/Resources/app"
WORKBENCH_JS="$APP_DIR/out/vs/workbench/workbench.desktop.main.js"
AGENT_JS="$APP_DIR/out/jetskiAgent/main.js"
PRODUCT_JSON="$APP_DIR/product.json"
BACKUP_DIR="$(dirname "$0")/.backup"

# --- Target 1: workbench.desktop.main.js ---
# Метод Gb() — подписка на USS "uss-modelPreferences" в workbench.
# Читает выбранную модель из USS и вызывает setSelectedModel для всего окна.
WB_ORIGINAL='async Gb(){const e=await this.eb.subscribe("uss-modelPreferences");this.D(Ii(i=>{const n=e.read(i),s=y5u(n);this.setSelectedModel(hs(bGl,{choice:{case:"model",value:s}}),void 0,!1)}))}'
WB_PATCHED='async Gb(){                                                                                                                                                                                }'

# --- Target 2: jetskiAgent/main.js ---
# Функция Rln — React-хук, обновляющий дропдаун при получении модели из USS.
RLN_ORIGINAL='Rln=(e,t,r)=>{let{modelLabel:n}=yln(e),a=xt(void 0);dt(()=>{if(n!==a.current){let i=t.find(s=>s.label===n);i&&(r(i),a.current=n)}},[n,t,r])}'
RLN_PATCHED='Rln=(e,t,r)=>{                                                                                                                                    }'

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

ensure_writable() {
    if [ ! -w "$1" ]; then
        echo -e "${YELLOW}⚠️  Нет прав на запись: $1${NC}"
        echo "   Пробую через sudo..."
        sudo chmod u+w "$1"
    fi
}

update_checksum() {
    local file_rel="$1"
    local file_abs="$APP_DIR/out/$file_rel"
    local new_cs
    new_cs=$(openssl dgst -sha256 -binary "$file_abs" | openssl base64 | tr -d '\n' | tr '+/' '-_' | sed 's/=*$//')
    perl -i -pe "s|\"$file_rel\":\\s*\"[^\"]+\"|\"$file_rel\": \"$new_cs\"|" "$PRODUCT_JSON"
}

check_patch() {
    local all_patched=true

    echo -e "${CYAN}=== Workbench (Gb method) ===${NC}"
    if grep -qF "$WB_PATCHED" "$WORKBENCH_JS" 2>/dev/null; then
        echo -e "  ${GREEN}✅ Патч применён${NC}"
    elif grep -qF "$WB_ORIGINAL" "$WORKBENCH_JS" 2>/dev/null; then
        echo -e "  ${YELLOW}⚠️  НЕ пропатчен${NC}"
        all_patched=false
    else
        echo -e "  ${RED}❌ Сигнатура не найдена (версия изменилась?)${NC}"
        all_patched=false
    fi

    echo -e "${CYAN}=== JetskiAgent (Rln function) ===${NC}"
    if grep -qF "$RLN_PATCHED" "$AGENT_JS" 2>/dev/null; then
        echo -e "  ${GREEN}✅ Патч применён${NC}"
    elif grep -qF "$RLN_ORIGINAL" "$AGENT_JS" 2>/dev/null; then
        echo -e "  ${YELLOW}⚠️  НЕ пропатчен${NC}"
        all_patched=false
    else
        echo -e "  ${RED}❌ Сигнатура не найдена (версия изменилась?)${NC}"
        all_patched=false
    fi

    $all_patched && return 0 || return 1
}

apply_patch() {
    echo "🔧 Применяю патч: per-window выбор модели..."
    echo ""

    # Проверяем что Antigravity установлен
    if [ ! -f "$WORKBENCH_JS" ] || [ ! -f "$AGENT_JS" ]; then
        echo -e "${RED}❌ Antigravity не найден${NC}"
        exit 1
    fi

    # Бэкап
    mkdir -p "$BACKUP_DIR"
    local needs_patch=false

    # --- Patch 1: Workbench Gb ---
    echo -e "${CYAN}=== Workbench: метод Gb() ===${NC}"
    if grep -qF "$WB_PATCHED" "$WORKBENCH_JS" 2>/dev/null; then
        echo -e "  ${GREEN}уже пропатчен${NC}"
    elif grep -qF "$WB_ORIGINAL" "$WORKBENCH_JS" 2>/dev/null; then
        cp "$WORKBENCH_JS" "$BACKUP_DIR/workbench.desktop.main.js.bak" 2>/dev/null || true
        ensure_writable "$WORKBENCH_JS"
        perl -i -pe 's/\Qasync Gb(){const e=await this.eb.subscribe("uss-modelPreferences");this.D(Ii(i=>{const n=e.read(i),s=y5u(n);this.setSelectedModel(hs(bGl,{choice:{case:"model",value:s}}),void 0,!1)}))}\E/async Gb(){                                                                                                                                                                                }/g' "$WORKBENCH_JS"
        echo -e "  ${GREEN}✅ пропатчен${NC}"
        needs_patch=true
    else
        echo -e "  ${RED}❌ Сигнатура Gb не найдена. Версия Antigravity изменилась.${NC}"
        echo "     Найти новую:"
        echo "     grep -oE 'async [A-Za-z]+\\(\\)\\{const [a-z]=await this\\.[a-z]+\\.subscribe\\(\"uss-modelPreferences\"\\).{0,200}' \"$WORKBENCH_JS\""
        exit 1
    fi

    # --- Patch 2: JetskiAgent Rln ---
    echo -e "${CYAN}=== JetskiAgent: функция Rln ===${NC}"
    if grep -qF "$RLN_PATCHED" "$AGENT_JS" 2>/dev/null; then
        echo -e "  ${GREEN}уже пропатчен${NC}"
    elif grep -qF "$RLN_ORIGINAL" "$AGENT_JS" 2>/dev/null; then
        cp "$AGENT_JS" "$BACKUP_DIR/main.js.bak" 2>/dev/null || true
        ensure_writable "$AGENT_JS"
        perl -i -pe "s/\QRln=(e,t,r)=>{let{modelLabel:n}=yln(e),a=xt(void 0);dt(()=>{if(n!==a.current){let i=t.find(s=>s.label===n);i&&(r(i),a.current=n)}},[n,t,r])}\E/Rln=(e,t,r)=>{                                                                                                                                    }/g" "$AGENT_JS"
        echo -e "  ${GREEN}✅ пропатчен${NC}"
        needs_patch=true
    else
        echo -e "  ${RED}❌ Сигнатура Rln не найдена. Версия Antigravity изменилась.${NC}"
        exit 1
    fi

    # --- Checksums ---
    if $needs_patch; then
        echo ""
        echo -e "${CYAN}=== Обновляю checksums ===${NC}"
        cp "$PRODUCT_JSON" "$BACKUP_DIR/product.json.bak" 2>/dev/null || true
        ensure_writable "$PRODUCT_JSON"
        update_checksum "vs/workbench/workbench.desktop.main.js"
        update_checksum "jetskiAgent/main.js"
        echo -e "  ${GREEN}✅ checksums обновлены${NC}"
    fi

    echo ""
    echo -e "${GREEN}✅ Патч применён успешно${NC}"
    echo -e "${YELLOW}🔄 Перезапустите Antigravity (Cmd+Q → открыть заново)${NC}"
}

revert_patch() {
    echo "🔧 Откатываю патч..."

    local reverted=false

    if [ -f "$BACKUP_DIR/workbench.desktop.main.js.bak" ]; then
        ensure_writable "$WORKBENCH_JS"
        cp "$BACKUP_DIR/workbench.desktop.main.js.bak" "$WORKBENCH_JS"
        echo -e "  ${GREEN}workbench восстановлен${NC}"
        reverted=true
    fi

    if [ -f "$BACKUP_DIR/main.js.bak" ]; then
        ensure_writable "$AGENT_JS"
        cp "$BACKUP_DIR/main.js.bak" "$AGENT_JS"
        echo -e "  ${GREEN}jetskiAgent восстановлен${NC}"
        reverted=true
    fi

    if [ -f "$BACKUP_DIR/product.json.bak" ]; then
        ensure_writable "$PRODUCT_JSON"
        cp "$BACKUP_DIR/product.json.bak" "$PRODUCT_JSON"
        echo -e "  ${GREEN}product.json восстановлен${NC}"
    fi

    if $reverted; then
        echo -e "${GREEN}✅ Оригинал восстановлен${NC}"
        echo -e "${YELLOW}🔄 Перезапустите Antigravity${NC}"
    else
        echo -e "${RED}❌ Бэкапы не найдены: $BACKUP_DIR/${NC}"
        exit 1
    fi
}

case "${1:-}" in
    --check)  check_patch ;;
    --revert) revert_patch ;;
    --help|-h)
        echo "Использование: $0 [--check|--revert|--help]"
        echo ""
        echo "  (без аргументов)  Применить патч"
        echo "  --check           Проверить статус патча"
        echo "  --revert          Откатить патч из бэкапа"
        ;;
    *)        apply_patch ;;
esac
