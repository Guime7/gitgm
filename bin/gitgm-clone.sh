#!/bin/sh
# ==============================================================================
# GitGM - Clone Subcommand (Restaura do Cloud e Clona Workspace)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm clone <nome-do-repositorio> [caminho-destino] [opções]

Baixa o backup criptografado do Google Drive, descriptografa o Git Bundle,
recria o servidor Bare local com o hook ativo e clona o workspace de trabalho.

Argumentos:
  <nome-do-repositorio>   Nome do repositório a restaurar (obrigatório)
  [caminho-destino]       Pasta de destino do workspace (Padrão: nome do repo)

Opções:
  --bare-only             Restaura apenas o Bare local sem clonar o workspace
  --force, -f             Sobrescreve o Bare local se já existir
  -h, --help              Exibe esta mensagem de ajuda

Exemplos:
  gitgm clone financas
  gitgm clone financas ./meu-projeto-financas
  gitgm clone backend-api --bare-only
EOF
}

REPO_NAME=""
TARGET_PATH=""
BARE_ONLY=0
FORCE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --bare-only)
            BARE_ONLY=1
            shift
            ;;
        --force|-f)
            FORCE=1
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        -*)
            log_error "Opção desconhecida: $1"
            show_help
            exit 1
            ;;
        *)
            if [ -z "$REPO_NAME" ]; then
                REPO_NAME="$1"
            elif [ -z "$TARGET_PATH" ]; then
                TARGET_PATH="$1"
            else
                log_error "Argumento inesperado: $1"
                show_help
                exit 1
            fi
            shift
            ;;
    esac
done

if [ -z "$REPO_NAME" ]; then
    log_error "Nome do repositório é obrigatório."
    show_help
    exit 1
fi

REPO_NAME=$(sanitize_repo_name "$REPO_NAME")
if [ -z "$TARGET_PATH" ]; then
    TARGET_PATH="$REPO_NAME"
fi

validate_dependencies
ensure_passphrase_exists

# Localiza arquivo de bundle no Cloud (suporta .bundle.gpg e .bundle puro, estruturado ou legado)
CLOUD_BACKUP=$(find_cloud_backup "$REPO_NAME")
IS_ENCRYPTED=0

if [ -z "$CLOUD_BACKUP" ] || [ ! -f "$CLOUD_BACKUP" ]; then
    log_error "Backup não encontrado no Cloud para '$REPO_NAME':"
    log_error "  Esperado em: $GITGM_CLOUD_DIR/$REPO_NAME/${REPO_NAME}.bundle[.gpg]"
    exit 1
fi

case "$CLOUD_BACKUP" in
    *.gpg) IS_ENCRYPTED=1 ;;
    *)     IS_ENCRYPTED=0 ;;
esac

BARE_DIR="$GITGM_REMOTES_DIR/${REPO_NAME}.git"
TEMP_DIR=$(get_temp_dir)
TEMP_BUNDLE="${TEMP_DIR}/gitgm_clone_${REPO_NAME}_$$.bundle"

cleanup_clone_temps() {
    rm -f "$TEMP_BUNDLE" 2>/dev/null || true
}
trap cleanup_clone_temps EXIT

log_header "Restaurando '$REPO_NAME' a partir do Cloud"

# 1. Preparação do Bundle (Descriptografia ou cópia direta)
if [ "$IS_ENCRYPTED" -eq 1 ]; then
    log_step "Descriptografando Git Bundle a partir do Cloud..."
    if is_true "$GITGM_USE_PASS_FILE" && [ -n "$GITGM_PASS_FILE" ] && [ -f "$GITGM_PASS_FILE" ]; then
        if ! gpg --yes --batch --passphrase-file "$GITGM_PASS_FILE" -o "$TEMP_BUNDLE" -d "$CLOUD_BACKUP" >/dev/null 2>&1; then
            log_error "Falha ao descriptografar o bundle. Verifique se a senha em $GITGM_PASS_FILE está correta."
            exit 1
        fi
    else
        if ! gpg --yes -o "$TEMP_BUNDLE" -d "$CLOUD_BACKUP"; then
            log_error "Falha ao descriptografar o bundle com o GnuPG."
            exit 1
        fi
    fi
    log_success "Bundle descriptografado com sucesso."
else
    log_step "Copiando Git Bundle direto a partir do Cloud..."
    cp "$CLOUD_BACKUP" "$TEMP_BUNDLE"
    log_success "Bundle carregado com sucesso."
fi

# 2. Recriação e Validação do Bare Repository Local
log_step "Recriando Bare Repository local em: $BARE_DIR"
if [ -d "$BARE_DIR" ]; then
    if [ "$FORCE" -eq 1 ]; then
        log_warn "Sobrescrevendo Bare Repository existente devido à flag --force."
        rm -rf "$BARE_DIR"
    else
        log_error "O Bare Repository já existe em: $BARE_DIR"
        log_error "Use --force para sobrescrevê-lo ou use outro nome."
        exit 1
    fi
fi

mkdir -p "$(dirname "$BARE_DIR")"
if ! git clone --bare "$TEMP_BUNDLE" "$BARE_DIR" --quiet >/dev/null 2>&1; then
    log_error "O bundle descriptografado está corrompido ou é inválido para o Git."
    exit 1
fi
log_success "Bare Repository recriado e validado a partir do backup."

# 4. Instalação do Hook post-receive no Bare
log_step "Instalando hook de backup no Bare..."
mkdir -p "$BARE_DIR/hooks"
cp "$SCRIPT_DIR/post-receive.sh" "$BARE_DIR/hooks/post-receive"
if [ -f "$SCRIPT_DIR/gitgm-common.sh" ]; then
    cp "$SCRIPT_DIR/gitgm-common.sh" "$BARE_DIR/hooks/gitgm-common.sh"
fi
chmod +x "$BARE_DIR/hooks/post-receive"
git --git-dir="$BARE_DIR" config gitgm.configfile "$GITGM_CONFIG_FILE"
log_success "Hook post-receive instalado e ativado."

if [ "$BARE_ONLY" -eq 1 ]; then
    log_success "Restauração do Bare '$REPO_NAME' concluída com sucesso (--bare-only)!"
    exit 0
fi

# 5. Clonagem do Workspace de Trabalho
log_step "Clonando Workspace em '$TARGET_PATH'..."
if [ -d "$TARGET_PATH" ] && [ "$(ls -A "$TARGET_PATH" 2>/dev/null)" ]; then
    log_error "A pasta de destino '$TARGET_PATH' já existe e não está vazia."
    exit 1
fi

git clone "$BARE_DIR" "$TARGET_PATH"
log_success "Workspace clonado em '$TARGET_PATH'."

echo ""
log_success "Projeto '$REPO_NAME' restaurado com sucesso!"
log_info "Remote 'origin' conectado ao Bare local com backup automático no Cloud ativo."
