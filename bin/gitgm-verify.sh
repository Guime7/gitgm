#!/bin/sh
# ==============================================================================
# GitGM - Verify Subcommand (Validação de Integridade do Cloud Backup)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPT_DIR/gitgm-common.sh"

show_help() {
    cat <<EOF
Uso: gitgm verify [nome-do-repositorio] [opções]

Verifica a integridade e recuperabilidade do backup no Google Drive:
  1. Valida o checksum SHA-256 contra o histórico de auditoria (audit.log).
  2. Testa a descriptografia com a senha GPG configurada.
  3. Executa o 'git bundle verify' para checar a integridade do repositório Git.

Argumentos:
  [nome-do-repositorio]   Repositório a verificar (Padrão: repo da pasta atual)

Opções:
  --all                   Verifica todos os repositórios encontrados no Cloud
  -h, --help              Exibe esta mensagem de ajuda

Exemplos:
  gitgm verify financas
  gitgm verify --all
EOF
}

TARGET_REPO=""
CHECK_ALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --all)
            CHECK_ALL=1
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

TEMP_DIR=$(get_temp_dir)

verify_single_repo() {
    repo_name="$1"
    repo_dir="$GITGM_CLOUD_DIR/$repo_name"
    audit_log="$repo_dir/audit.log"
    meta_file="$repo_dir/metadata.json"
    backup_file=$(find_cloud_backup "$repo_name")
    is_encrypted=0

    if [ -z "$backup_file" ] || [ ! -f "$backup_file" ]; then
        log_error "Backup de '$repo_name' não encontrado em $repo_dir."
        return 1
    fi

    case "$backup_file" in
        *.gpg) is_encrypted=1 ;;
        *)     is_encrypted=0 ;;
    esac

    if [ ! -f "$audit_log" ] && [ -f "$GITGM_CLOUD_DIR/${repo_name}.log" ]; then
        audit_log="$GITGM_CLOUD_DIR/${repo_name}.log"
    fi

    log_step "Verificando repositório '$repo_name'..."

    # 1. SHA-256 e Audit Log
    current_sha=$(sha256sum "$backup_file" | awk '{print $1}')
    if [ -f "$audit_log" ]; then
        last_logged_sha=$(grep "SHA256=" "$audit_log" | tail -1 | sed 's/.*SHA256=\([^ |]*\).*/\1/' || echo "")
        if [ -n "$last_logged_sha" ]; then
            if [ "$current_sha" = "$last_logged_sha" ]; then
                printf "   • SHA-256 Audit: ${C_GREEN}VÁLIDO${C_RESET} (%s)\n" "$current_sha"
            else
                printf "   • SHA-256 Audit: ${C_RED}DIVERGENTE${C_RESET} (Atual: %s, Log: %s)\n" "$current_sha" "$last_logged_sha"
                return 1
            fi
        fi
    fi

    tmp_bundle="${TEMP_DIR}/gitgm_verify_${repo_name}_$$.bundle"
    cleanup_tmp() { rm -f "$tmp_bundle" 2>/dev/null || true; }

    # 2. Descriptografia GPG ou carregamento direto
    if [ "$is_encrypted" -eq 1 ]; then
        GPG_ERR="${TEMP_DIR}/gitgm_gpg_err_${repo_name}_$$.log"
        if is_true "$GITGM_USE_PASS_FILE" && [ -n "$GITGM_PASS_FILE" ] && [ -f "$GITGM_PASS_FILE" ]; then
            if ! gpg --yes --batch --passphrase-file "$GITGM_PASS_FILE" -o "$tmp_bundle" -d "$backup_file" >"$GPG_ERR" 2>&1; then
                printf "   • Decodificação GPG: ${C_RED}FALHA${C_RESET} (Senha incorreta ou arquivo corrompido)\n"
                cat "$GPG_ERR" >&2 2>/dev/null || true
                rm -f "$GPG_ERR" 2>/dev/null || true
                cleanup_tmp
                return 1
            fi
        else
            if ! gpg --yes -o "$tmp_bundle" -d "$backup_file" 2>"$GPG_ERR"; then
                printf "   • Decodificação GPG: ${C_RED}FALHA${C_RESET} (Senha incorreta ou arquivo corrompido)\n"
                cat "$GPG_ERR" >&2 2>/dev/null || true
                rm -f "$GPG_ERR" 2>/dev/null || true
                cleanup_tmp
                return 1
            fi
        fi
        rm -f "$GPG_ERR" 2>/dev/null || true
        printf "   • Decodificação GPG: ${C_GREEN}SUCESSO${C_RESET}\n"
    else
        cp "$backup_file" "$tmp_bundle"
        printf "   • Modo: ${C_CYAN}Bundle Direto (Sem criptografia)${C_RESET}\n"
    fi

    # 3. Validação do Git Bundle
    tmp_verify_bare="${TEMP_DIR}/gitgm_verify_bare_${repo_name}_$$"
    if ! git clone --bare "$tmp_bundle" "$tmp_verify_bare" --quiet >/dev/null 2>&1; then
        printf "   • Integridade do Bundle: ${C_RED}CORROMPIDO (Falha ao ler objetos Git)${C_RESET}\n"
        rm -rf "$tmp_verify_bare" "$tmp_bundle" 2>/dev/null || true
        return 1
    fi
    rm -rf "$tmp_verify_bare" 2>/dev/null || true
    printf "   • Integridade do Bundle: ${C_GREEN}VÁLIDO (Refs e Objetos OK)${C_RESET}\n"

    cleanup_tmp
    log_success "Repositório '$repo_name' 100% íntegro e recuperável!"
    return 0
}

log_header "Verificação de Integridade GitGM"

if [ "$CHECK_ALL" -eq 1 ]; then
    TOTAL=0
    PASSED=0
    FAILED=0

    if [ -d "$GITGM_CLOUD_DIR" ]; then
        for r_dir in "$GITGM_CLOUD_DIR"/*; do
            if [ -d "$r_dir" ]; then
                r_name=$(basename "$r_dir")
                TOTAL=$((TOTAL + 1))
                if verify_single_repo "$r_name"; then
                    PASSED=$((PASSED + 1))
                else
                    FAILED=$((FAILED + 1))
                fi
                echo ""
            fi
        done
    fi

    log_header "Resultado da Verificação"
    echo "Total verificado: $TOTAL | Aprovados: $PASSED | Falhas: $FAILED"
    if [ "$FAILED" -gt 0 ]; then
        exit 1
    fi
else
    if [ -z "$TARGET_REPO" ]; then
        if [ -d ".git" ]; then
            TARGET_REPO=$(basename "$PWD")
        else
            log_error "Informe o nome do repositório ou use --all."
            show_help
            exit 1
        fi
    fi
    TARGET_REPO=$(sanitize_repo_name "$TARGET_REPO")
    verify_single_repo "$TARGET_REPO"
fi
