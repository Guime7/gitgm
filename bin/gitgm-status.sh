#!/bin/sh
# ==============================================================================
# GitGM - Status Subcommand (Exibe integridade e sincronia do repositório)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm status [nome-do-repositorio] [opções]

Exibe o status detalhado de sincronia entre Workspace local, Servidor Bare
e o Backup Criptografado no Google Drive.

Argumentos:
  [nome-do-repositorio]  Nome do repositório (Padrão: repositório da pasta atual)

Opções:
  -h, --help             Exibe esta mensagem de ajuda
EOF
}

REPO_NAME=""

while [ $# -gt 0 ]; do
    case "$1" in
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
            fi
            shift
            ;;
    esac
done

if [ -z "$REPO_NAME" ]; then
    if [ -d ".git" ]; then
        REPO_NAME=$(basename "$PWD")
    else
        log_error "Não está em uma pasta com Git e nenhum nome de repositório foi fornecido."
        show_help
        exit 1
    fi
fi

REPO_NAME=$(sanitize_repo_name "$REPO_NAME")
BARE_PATH="$GITGM_REMOTES_DIR/${REPO_NAME}.git"
CLOUD_DIR="$GITGM_CLOUD_DIR/$REPO_NAME"
CLOUD_GPG="$CLOUD_DIR/${REPO_NAME}.bundle.gpg"
META_FILE="$CLOUD_DIR/metadata.json"
AUDIT_LOG="$CLOUD_DIR/audit.log"

log_header "Status do Repositório: $REPO_NAME"

# 1. Workspace Local
printf "${C_BOLD}1. Workspace Local:${C_RESET}\n"
if [ -d ".git" ]; then
    WS_HEAD=$(git rev-parse HEAD 2>/dev/null || echo "sem commits")
    WS_BRANCH=$(git branch --show-current 2>/dev/null || echo "detached")
    WS_DIRTY=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ' || echo 0)
    printf "   • Pasta:   %s\n" "$PWD"
    printf "   • Branch:  %s\n" "$WS_BRANCH"
    printf "   • Commit:  %s\n" "$WS_HEAD"
    if [ "$WS_DIRTY" -gt 0 ]; then
        printf "   • Estado:  ${C_YELLOW}%s alterações não commitadas${C_RESET}\n" "$WS_DIRTY"
    else
        printf "   • Estado:  ${C_GREEN}Árvore de trabalho limpa${C_RESET}\n"
    fi
else
    printf "   • Estado:  ${C_DIM}(Comando executado fora da pasta de trabalho deste projeto)${C_RESET}\n"
fi

# 2. Servidor Bare Local
printf "\n${C_BOLD}2. Bare Repository (Servidor Local):${C_RESET}\n"
if [ -d "$BARE_PATH" ]; then
    BARE_HEAD=$(git --git-dir="$BARE_PATH" rev-parse HEAD 2>/dev/null || echo "vazio")
    BARE_HOOK="$BARE_PATH/hooks/post-receive"
    printf "   • Caminho: %s\n" "$BARE_PATH"
    printf "   • Commit:  %s\n" "$BARE_HEAD"
    if [ -x "$BARE_HOOK" ]; then
        printf "   • Hook:    ${C_GREEN}Ativo (post-receive instalado)${C_RESET}\n"
    else
        printf "   • Hook:    ${C_RED}Inativo ou sem permissão de execução${C_RESET}\n"
    fi
else
    printf "   • Estado:  ${C_RED}Não encontrado em %s${C_RESET}\n" "$BARE_PATH"
fi

# 3. Backup no Cloud
CLOUD_BACKUP=$(find_cloud_backup "$REPO_NAME")
IS_ENC="não"

if [ -n "$CLOUD_BACKUP" ] && [ -f "$CLOUD_BACKUP" ]; then
    case "$CLOUD_BACKUP" in
        *.gpg)
            if [ -d "$CLOUD_DIR" ]; then
                IS_ENC="sim (GnuPG AES-256)"
            else
                IS_ENC="sim (Legado)"
            fi
            ;;
        *)
            if [ -d "$CLOUD_DIR" ]; then
                IS_ENC="não (Bundle direto)"
            else
                IS_ENC="não (Legado)"
            fi
            ;;
    esac
fi

printf "\n${C_BOLD}3. Backup no Cloud (Google Drive):${C_RESET}\n"
if [ -n "$CLOUD_BACKUP" ] && [ -f "$CLOUD_BACKUP" ]; then
    BACKUP_SIZE=$(wc -c < "$CLOUD_BACKUP" 2>/dev/null | tr -d ' ' || echo 0)
    CURRENT_SHA=$(sha256sum "$CLOUD_BACKUP" | awk '{print $1}')
    printf "   • Arquivo:      %s (%s bytes)\n" "$CLOUD_BACKUP" "$BACKUP_SIZE"
    printf "   • Criptografia: %s\n" "$IS_ENC"
    printf "   • SHA-256:      %s\n" "$CURRENT_SHA"

    if [ -f "$META_FILE" ]; then
        CLOUD_COMMIT=$(grep '"commit_hash":' "$META_FILE" | head -1 | sed 's/.*: "\(.*\)".*/\1/' || echo "-")
        CLOUD_DATE=$(grep '"updated_at":' "$META_FILE" | head -1 | sed 's/.*: "\(.*\)".*/\1/' || echo "-")
        printf "   • Commit:       %s\n" "$CLOUD_COMMIT"
        printf "   • Backup:       %s\n" "$CLOUD_DATE"
    fi
else
    printf "   • Estado:       ${C_RED}Nenhum backup encontrado em %s${C_RESET}\n" "$CLOUD_DIR"
fi

# 4. Diagnóstico de Sincronia
printf "\n${C_BOLD}Diagnóstico:${C_RESET}\n"
if [ -d "$BARE_PATH" ] && [ -n "$CLOUD_BACKUP" ] && [ -f "$CLOUD_BACKUP" ]; then
    if [ -n "$CLOUD_COMMIT" ] && [ "$BARE_HEAD" = "$CLOUD_COMMIT" ]; then
        log_success "Servidor Bare e Cloud estão perfeitamente sincronizados no commit $BARE_HEAD."
    else
        log_warn "O Bare local e o Cloud possuem commits diferentes. Faça um 'git push' ou 'gitgm backup $REPO_NAME'."
    fi
fi
