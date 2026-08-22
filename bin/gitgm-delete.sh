#!/bin/sh
# ==============================================================================
# GitGM - Delete / Cleanup Subcommand (Remoção Segura de Repositórios)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm delete <nome-do-repositorio> [opções]
  ou: gitgm rm <nome-do-repositorio> [opções]

Remove repositórios que você não quer mais, limpando o servidor Bare local
e/ou a pasta de backup criptografada no Google Drive.

Opções:
  --all               Remove tanto o Bare local quanto o backup no Cloud (Padrão)
  --cloud-only        Remove apenas o backup no Google Drive
  --bare-only         Remove apenas o Bare repository local
  -f, --force         Ignora perguntas de confirmação de segurança
  -h, --help          Exibe esta mensagem de ajuda

Exemplos:
  gitgm delete projeto-antigo
  gitgm delete projeto-antigo --force
  gitgm delete rascunho --cloud-only
EOF
}

REPO_NAME=""
TARGET_SCOPE="all"
FORCE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --all)
            TARGET_SCOPE="all"
            shift
            ;;
        --cloud-only)
            TARGET_SCOPE="cloud"
            shift
            ;;
        --bare-only)
            TARGET_SCOPE="bare"
            shift
            ;;
        -f|--force)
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
    log_error "Nome do repositório é obrigatório para exclusão."
    show_help
    exit 1
fi

REPO_NAME=$(sanitize_repo_name "$REPO_NAME")
BARE_DIR="$GITGM_REMOTES_DIR/${REPO_NAME}.git"
CLOUD_REPO_DIR="$GITGM_CLOUD_DIR/$REPO_NAME"
CLOUD_LEGACY_GPG="$GITGM_CLOUD_DIR/${REPO_NAME}.bundle.gpg"
CLOUD_LEGACY_BUNDLE="$GITGM_CLOUD_DIR/${REPO_NAME}.bundle"
CLOUD_LEGACY_LOG="$GITGM_CLOUD_DIR/${REPO_NAME}.log"

BARE_EXISTS=0
CLOUD_EXISTS=0

[ -d "$BARE_DIR" ] && BARE_EXISTS=1
if [ -d "$CLOUD_REPO_DIR" ] || [ -f "$CLOUD_LEGACY_GPG" ] || [ -f "$CLOUD_LEGACY_BUNDLE" ]; then
    CLOUD_EXISTS=1
fi

if [ "$BARE_EXISTS" -eq 0 ] && [ "$CLOUD_EXISTS" -eq 0 ]; then
    log_warn "Nenhum registro encontrado para o repositório '$REPO_NAME' (nem no Bare local nem no Cloud)."
    exit 0
fi

log_header "Exclusão do Repositório GitGM: $REPO_NAME"

echo "Itens identificados:"
if [ "$BARE_EXISTS" -eq 1 ]; then
    printf "  • Bare local:   ${C_CYAN}%s${C_RESET}\n" "$BARE_DIR"
fi
if [ "$CLOUD_EXISTS" -eq 1 ]; then
    printf "  • Backup Cloud:  ${C_CYAN}%s${C_RESET}\n" "$CLOUD_REPO_DIR"
fi

if [ "$FORCE" -eq 0 ]; then
    if [ -t 0 ]; then
        printf "\n${C_RED}${C_BOLD}Tem certeza de que deseja DELETAR estes dados? Esta ação é irreversível!${C_RESET} (s/N): "
        read -r resp
        case "$resp" in
            [sS][iI][mM]|[sS]|[yY][eE][sS]|[yY]) ;;
            *) log_info "Operação cancelada pelo usuário."; exit 0 ;;
        esac
    else
        log_error "Ambiente não interativo. Para confirmar a exclusão, execute com a flag --force."
        exit 1
    fi
fi

# Execução da limpeza
if [ "$TARGET_SCOPE" = "all" ] || [ "$TARGET_SCOPE" = "bare" ]; then
    if [ -d "$BARE_DIR" ]; then
        log_step "Removendo Bare repository local ($BARE_DIR)..."
        rm -rf "$BARE_DIR"
        log_success "Bare local removido."
    fi
fi

if [ "$TARGET_SCOPE" = "all" ] || [ "$TARGET_SCOPE" = "cloud" ]; then
    if [ -d "$CLOUD_REPO_DIR" ]; then
        log_step "Removendo pasta de backup no Cloud ($CLOUD_REPO_DIR)..."
        rm -rf "$CLOUD_REPO_DIR"
        log_success "Backup no Cloud removido."
    fi
    # Limpeza legada
    if [ -f "$CLOUD_LEGACY_GPG" ] || [ -f "$CLOUD_LEGACY_BUNDLE" ]; then
        rm -f "$CLOUD_LEGACY_GPG" "$CLOUD_LEGACY_BUNDLE" "$CLOUD_LEGACY_LOG" 2>/dev/null || true
    fi
fi

log_success "Limpeza do repositório '$REPO_NAME' concluída com sucesso!"
