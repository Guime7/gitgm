#!/bin/sh
# ==============================================================================
# GitGM - Audit Subcommand (Consulta o Histórico de Auditoria do Cloud)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm audit [nome-do-repositorio] [opções]

Exibe o histórico de auditoria (audit.log) com registros de commits,
alterações de chave, datas e checksums SHA-256 no Google Drive.

Argumentos:
  [nome-do-repositorio]   Repositório a consultar (Padrão: repo da pasta atual)

Opções:
  -n, --lines <N>         Número de registros recentes a exibir (Padrão: 20)
  -h, --help              Exibe esta mensagem de ajuda

Exemplos:
  gitgm audit financas
  gitgm audit financas -n 50
EOF
}

REPO_NAME=""
LINES=20

while [ $# -gt 0 ]; do
    case "$1" in
        -n|--lines)
            LINES="$2"
            shift 2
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
            fi
            shift
            ;;
    esac
done

if [ -z "$REPO_NAME" ]; then
    if [ -d ".git" ]; then
        REPO_NAME=$(basename "$PWD")
    else
        log_error "Informe o nome do repositório ou execute dentro de uma pasta Git."
        show_help
        exit 1
    fi
fi

REPO_NAME=$(sanitize_repo_name "$REPO_NAME")
AUDIT_LOG="$GITGM_CLOUD_DIR/$REPO_NAME/audit.log"

if [ ! -f "$AUDIT_LOG" ] && [ -f "$GITGM_CLOUD_DIR/${REPO_NAME}.log" ]; then
    AUDIT_LOG="$GITGM_CLOUD_DIR/${REPO_NAME}.log"
fi

if [ ! -f "$AUDIT_LOG" ]; then
    log_error "Arquivo de auditoria não encontrado para '$REPO_NAME' em: $AUDIT_LOG"
    exit 1
fi

log_header "Log de Auditoria: $REPO_NAME"
printf "Origem: ${C_CYAN}%s${C_RESET}\n\n" "$AUDIT_LOG"

tail -n "$LINES" "$AUDIT_LOG" | while IFS= read -r line; do
    printf "${C_DIM}%s${C_RESET}\n" "$line"
done
