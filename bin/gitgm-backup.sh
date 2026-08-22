#!/bin/sh
# ==============================================================================
# GitGM - Backup Subcommand (Força a execução manual de backup no Cloud)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm backup [nome-do-repositorio] [opções]

Força a geração imediata de um Git Bundle criptografado e envio para o Google Drive
a partir do Bare repository local.

Argumentos:
  [nome-do-repositorio]   Nome do repositório a fazer backup (Padrão: pasta atual)

Opções:
  --all                   Gera backup de todos os repositórios locais gerenciados
  -h, --help              Exibe esta mensagem de ajuda

Exemplos:
  gitgm backup
  gitgm backup financas
  gitgm backup --all
EOF
}

TARGET_REPO=""
BACKUP_ALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --all)
            BACKUP_ALL=1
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
            if [ -z "$TARGET_REPO" ]; then
                TARGET_REPO="$1"
            fi
            shift
            ;;
    esac
done

validate_dependencies
ensure_passphrase_exists

backup_single() {
    repo_name="$1"
    bare_path="$GITGM_REMOTES_DIR/${repo_name}.git"

    if [ ! -d "$bare_path" ]; then
        log_error "Bare repository não encontrado em: $bare_path"
        return 1
    fi

    log_step "Executando backup manual para '$repo_name'..."
    (
        cd "$bare_path"
        sh "$SCRIPT_DIR/post-receive.sh"
    )
}

if [ "$BACKUP_ALL" -eq 1 ]; then
    log_header "Backup em Lote de Todos os Repositórios"
    COUNT=0
    if [ -d "$GITGM_REMOTES_DIR" ]; then
        for b_dir in "$GITGM_REMOTES_DIR"/*.git; do
            if [ -d "$b_dir" ]; then
                r_name=$(basename "$b_dir" .git)
                backup_single "$r_name"
                COUNT=$((COUNT + 1))
            fi
        done
    fi
    log_success "Backup concluído para $COUNT repositório(s)!"
else
    if [ -z "$TARGET_REPO" ]; then
        if [ -d ".git" ]; then
            TARGET_REPO=$(basename "$PWD")
        else
            log_error "Informe o nome do repositório ou execute em uma pasta de projeto."
            show_help
            exit 1
        fi
    fi
    TARGET_REPO=$(sanitize_repo_name "$TARGET_REPO")
    backup_single "$TARGET_REPO"
fi
