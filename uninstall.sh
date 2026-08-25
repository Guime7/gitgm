#!/bin/sh
# ==============================================================================
# GitGM - Desinstalador de Nivel de Usuario
# ==============================================================================
set -e

C_RESET="\033[0m"
C_BOLD="\033[1m"
C_GREEN="\033[32m"
C_CYAN="\033[36m"
C_YELLOW="\033[33m"
C_MAGENTA="\033[35m"
C_RED="\033[31m"

log_info() { printf "${C_CYAN}ℹ %s${C_RESET}\n" "$*"; }
log_success() { printf "${C_GREEN}✔ %s${C_RESET}\n" "$*"; }
log_warn() { printf "${C_YELLOW}⚠ %s${C_RESET}\n" "$*"; }

printf "\n${C_BOLD}${C_MAGENTA}=== Desinstalador do GitGM ===${C_RESET}\n\n"

PURGE=0
for arg in "$@"; do
    case "$arg" in
        --purge) PURGE=1 ;;
        -h|--help)
            echo "Uso: ./uninstall.sh [--purge]"
            exit 0
            ;;
    esac
done

TARGET_BASE_DIR="${HOME}/.gitgm"
TARGET_APP_DIR="${TARGET_BASE_DIR}/app"

# 1. Remover alias
if [ "$(git config --global --get alias.gm 2>/dev/null)" = "!gitgm" ]; then
    git config --global --unset alias.gm 2>/dev/null || true
    log_success "Alias 'git gm' removido do Git."
fi

# 2. Remover arquivos do App
if [ -d "$TARGET_APP_DIR" ]; then
    rm -rf "$TARGET_APP_DIR"
    log_success "Arquivos da aplicacao removidos ($TARGET_APP_DIR)."
fi

# 3. Remover entrada do PATH no shell rc se existir
for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.profile"; do
    if [ -f "$rc" ] && grep -q ".gitgm/app" "$rc" 2>/dev/null; then
        # Remove a linha do PATH
        grep -v ".gitgm/app" "$rc" | grep -v "# GitGM CLI" > "${rc}.tmp" && mv "${rc}.tmp" "$rc"
        log_success "Entrada do GitGM removida de $rc"
    fi
done

if [ "$PURGE" -eq 1 ]; then
    if [ -d "$TARGET_BASE_DIR" ]; then
        rm -rf "$TARGET_BASE_DIR"
        log_success "Diretorio completo ~/.gitgm removido com sucesso."
    fi
else
    log_info "Seus repositorios locais e configuracoes em '$TARGET_BASE_DIR' foram preservados."
    log_info "Caso deseje remover tudo, execute: ./uninstall.sh --purge"
fi

printf "\n${C_GREEN}✔ Desinstalacao concluida com sucesso!${C_RESET}\n\n"
