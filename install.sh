#!/bin/sh
# ==============================================================================
# GitGM - Instalador de Nivel de Usuario (Linux / macOS / Git Bash)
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
log_error() { printf "${C_RED}${C_BOLD}✖ [GitGM Erro] %s${C_RESET}\n" "$*" >&2; }

printf "\n${C_BOLD}${C_MAGENTA}=== Instalador do GitGM (Nivel de Usuario) ===${C_RESET}\n\n"

if ! command -v git >/dev/null 2>&1; then
    log_error "Git nao foi encontrado no sistema."
    exit 1
fi

SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_BASE_DIR="${HOME}/.gitgm"
TARGET_APP_DIR="${TARGET_BASE_DIR}/app"

IN_PLACE=0
NO_SETUP=0
NO_ALIAS=0

for arg in "$@"; do
    case "$arg" in
        --in-place) IN_PLACE=1 ;;
        --no-setup) NO_SETUP=1 ;;
        --no-alias) NO_ALIAS=1 ;;
        -h|--help)
            echo "Uso: ./install.sh [--in-place] [--no-setup] [--no-alias]"
            exit 0
            ;;
    esac
done

if [ "$IN_PLACE" -eq 1 ]; then
    INSTALL_DIR="$SOURCE_DIR"
    log_info "Modo In-Place: usando '$INSTALL_DIR'"
else
    INSTALL_DIR="$TARGET_APP_DIR"
    log_info "Copiando arquivos para '$INSTALL_DIR'..."
    mkdir -p "$TARGET_APP_DIR/bin"
    cp -f "$SOURCE_DIR/gitgm.sh" "$TARGET_APP_DIR/"
    cp -f "$SOURCE_DIR/gitgm" "$TARGET_APP_DIR/"
    [ -f "$SOURCE_DIR/gitgm.cmd" ] && cp -f "$SOURCE_DIR/gitgm.cmd" "$TARGET_APP_DIR/"
    [ -f "$SOURCE_DIR/README.md" ] && cp -f "$SOURCE_DIR/README.md" "$TARGET_APP_DIR/"
    [ -f "$SOURCE_DIR/LICENSE" ] && cp -f "$SOURCE_DIR/LICENSE" "$TARGET_APP_DIR/"
    cp -rf "$SOURCE_DIR/bin/"* "$TARGET_APP_DIR/bin/"
    chmod +x "$TARGET_APP_DIR/gitgm" "$TARGET_APP_DIR/gitgm.sh" "$TARGET_APP_DIR/bin/"*.sh 2>/dev/null || true
    log_success "Arquivos copiados com sucesso."
fi

# Configura PATH no perfil do usuario shell se necessario
SHELL_RC=""
if [ -n "$BASH_VERSION" ] || [ -f "$HOME/.bashrc" ]; then
    SHELL_RC="$HOME/.bashrc"
elif [ -n "$ZSH_VERSION" ] || [ -f "$HOME/.zshrc" ]; then
    SHELL_RC="$HOME/.zshrc"
elif [ -f "$HOME/.profile" ]; then
    SHELL_RC="$HOME/.profile"
fi

if [ -n "$SHELL_RC" ]; then
    if ! grep -q ".gitgm/app" "$SHELL_RC" 2>/dev/null; then
        echo "" >> "$SHELL_RC"
        echo '# GitGM CLI' >> "$SHELL_RC"
        echo 'export PATH="$HOME/.gitgm/app:$PATH"' >> "$SHELL_RC"
        log_success "PATH adicionado ao $SHELL_RC"
    else
        log_success "PATH ja configurado em $SHELL_RC"
    fi
fi

# Configura alias do Git
if [ "$NO_ALIAS" -eq 0 ]; then
    git config --global alias.gm "!gitgm" || log_warn "Nao foi possivel definir o alias 'git gm'."
    log_success "Alias 'git gm' registrado no Git."
fi

printf "\n${C_GREEN}✔ Instalacao do GitGM concluida com sucesso!${C_RESET}\n\n"

if [ "$NO_SETUP" -eq 0 ]; then
    log_info "Iniciando configuracao do GitGM (setup)..."
    sh "$INSTALL_DIR/gitgm.sh" setup
fi
