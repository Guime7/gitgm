#!/bin/sh
# ==============================================================================
# GitGM - Post-Receive Hook (Backup Automático no Google Drive)
# ==============================================================================
set -e

# Carrega biblioteca comum se disponível
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$SCRIPT_DIR/gitgm-common.sh" ]; then
    . "$SCRIPT_DIR/gitgm-common.sh"
else
    # Fallback caso o hook seja executado isolado
    GITGM_HOME_DIR="${HOME}/.gitgm"
    GITGM_CONFIG_FILE="${GITGM_HOME_DIR}/config"
    if [ -f "$GITGM_CONFIG_FILE" ]; then
        . "$GITGM_CONFIG_FILE"
    fi
    GITGM_CLOUD_DIR="${GITGM_CLOUD_DIR:-"G:/Meu Drive/gitgm-cloud"}"
    GITGM_PASS_FILE="${GITGM_PASS_FILE:-"${GITGM_HOME_DIR}/passphrase"}"
    GITGM_CIPHER="${GITGM_CIPHER:-"AES256"}"
fi

# Tratamento de erro rigoroso
FAIL=0
cleanup_on_error() {
    EXIT_CODE=$?
    if [ $EXIT_CODE -ne 0 ] || [ $FAIL -ne 0 ]; then
        printf "\n\033[31;1m✖ [GitGM ERRO] O backup automático na nuvem FALHOU!\033[0m\n" >&2
        if is_true "$GITGM_ENCRYPTION" && is_true "$GITGM_USE_PASS_FILE"; then
            printf "\033[33m⚠ Verifique se o Google Drive está conectado e se o arquivo de senha existe em:\033[0m\n" >&2
            printf "  %s\n\n" "$GITGM_PASS_FILE" >&2
        else
            printf "\033[33m⚠ Verifique se o Google Drive está conectado e acessível.\033[0m\n\n" >&2
        fi
    fi
    # Limpa temporários
    [ -n "$TMP_BUNDLE" ] && rm -f "$TMP_BUNDLE" "$TMP_BUNDLE.gpg" 2>/dev/null || true
}
trap cleanup_on_error EXIT

# 1. Identificação do Repositório
REPO_NAME=$(basename "$PWD" .git)

if [ -z "$REPO_NAME" ]; then
    echo "Erro: Não foi possível identificar o nome do repositório a partir de $PWD" >&2
    exit 1
fi

# 2. Definição de Destinos e Pastas
DEST_REPO_DIR="$GITGM_CLOUD_DIR/$REPO_NAME"
if is_true "$GITGM_ENCRYPTION"; then
    DEST_BACKUP="$DEST_REPO_DIR/${REPO_NAME}.bundle.gpg"
else
    DEST_BACKUP="$DEST_REPO_DIR/${REPO_NAME}.bundle"
fi
AUDIT_LOG="$DEST_REPO_DIR/audit.log"
METADATA_FILE="$DEST_REPO_DIR/metadata.json"

TEMP_DIR=$(get_temp_dir 2>/dev/null || echo "/tmp")
TMP_BUNDLE="${TEMP_DIR}/gitgm_${REPO_NAME}_$$.bundle"

# 3. Metadados do Git
COMMIT_HASH=$(git rev-parse HEAD 2>/dev/null || echo "initial")
COMMIT_MSG=$(git log -1 --pretty=format:"%s" 2>/dev/null | tr '"\r\n' "'  " || echo "Sem mensagem")
COMMIT_DATE=$(git log -1 --pretty=format:"%cI" 2>/dev/null || date -Iseconds 2>/dev/null || date)
COMMIT_AUTHOR=$(git log -1 --pretty=format:"%an <%ae>" 2>/dev/null | tr '"\r\n' "'  " || echo "Desconhecido")
TOTAL_COMMITS=$(git rev-list --count HEAD 2>/dev/null || echo 0)
TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")

printf "\n\033[35;1m➜ [GitGM] Iniciando backup automático para '%s'...\033[0m\n" "$REPO_NAME"
printf "  • Commit: \033[36m%s\033[0m (Total: %s commits)\n" "$COMMIT_HASH" "$TOTAL_COMMITS"

# 4. Validação do arquivo de senha se configurado
if is_true "$GITGM_ENCRYPTION" && is_true "$GITGM_USE_PASS_FILE"; then
    if [ ! -f "$GITGM_PASS_FILE" ] || [ ! -s "$GITGM_PASS_FILE" ]; then
        printf "\033[31m✖ Erro: Arquivo de senha não encontrado ou vazio em: %s\033[0m\n" "$GITGM_PASS_FILE" >&2
        FAIL=1
        exit 1
    fi
fi

# 5. Criação da pasta de destino no Cloud
if ! mkdir -p "$DEST_REPO_DIR" 2>/dev/null; then
    printf "\033[31m✖ Erro: Não foi possível criar o diretório de destino no Cloud: %s\033[0m\n" "$DEST_REPO_DIR" >&2
    FAIL=1
    exit 1
fi

# 6. Geração do Bundle
printf "  • Gerando Git Bundle completo..."
if ! git bundle create "$TMP_BUNDLE" --all --quiet >/dev/null 2>&1; then
    printf "\033[31m FALHA\033[0m\n"
    FAIL=1
    exit 1
fi
printf "\033[32m OK\033[0m\n"

# 7. Criptografia Simétrica GPG ou Processamento Direto
TMP_FINAL="$TMP_BUNDLE"

if is_true "$GITGM_ENCRYPTION"; then
    printf "  • Criptografando com %s..." "$GITGM_CIPHER"
    TMP_GPG="${TMP_BUNDLE}.gpg"
    TMP_GPG_LOG="${TEMP_DIR}/gitgm_gpg_hook_${REPO_NAME}_$$.log"

    if is_true "$GITGM_USE_PASS_FILE" && [ -n "$GITGM_PASS_FILE" ] && [ -f "$GITGM_PASS_FILE" ]; then
        if ! gpg --yes --armor --batch --passphrase-file "$GITGM_PASS_FILE" --symmetric --cipher-algo "$GITGM_CIPHER" \
            --emit-version \
            --set-filename "${REPO_NAME}.bundle" \
            --comment "GitGM Cloud Backup" \
            --comment "Projeto: $REPO_NAME" \
            --comment "Commit-SHA: $COMMIT_HASH" \
            --comment "Commit-Date: $COMMIT_DATE" \
            --comment "Commit-Msg: $COMMIT_MSG" \
            --comment "Total-Commits: $TOTAL_COMMITS" \
            --comment "Backup-Timestamp: $TIMESTAMP" \
            -o "$TMP_GPG" "$TMP_BUNDLE" >"$TMP_GPG_LOG" 2>&1; then
            printf "\033[31m FALHA\033[0m\n"
            cat "$TMP_GPG_LOG" >&2 2>/dev/null || true
            rm -f "$TMP_GPG_LOG" 2>/dev/null || true
            FAIL=1
            exit 1
        fi
    else
        # Modo interativo (sem arquivo de senha)
        printf " (solicitando senha ao GnuPG)\n"
        if ! gpg --yes --armor --symmetric --cipher-algo "$GITGM_CIPHER" \
            --emit-version \
            --set-filename "${REPO_NAME}.bundle" \
            --comment "GitGM Cloud Backup" \
            --comment "Projeto: $REPO_NAME" \
            --comment "Commit-SHA: $COMMIT_HASH" \
            --comment "Commit-Date: $COMMIT_DATE" \
            --comment "Commit-Msg: $COMMIT_MSG" \
            --comment "Total-Commits: $TOTAL_COMMITS" \
            --comment "Backup-Timestamp: $TIMESTAMP" \
            -o "$TMP_GPG" "$TMP_BUNDLE" 2>"$TMP_GPG_LOG"; then
            printf "\033[31m✖ Falha na criptografia GnuPG.\033[0m\n"
            cat "$TMP_GPG_LOG" >&2 2>/dev/null || true
            rm -f "$TMP_GPG_LOG" 2>/dev/null || true
            FAIL=1
            exit 1
        fi
    fi
    rm -f "$TMP_GPG_LOG" 2>/dev/null || true
    TMP_FINAL="$TMP_GPG"
    printf "\033[32m OK\033[0m\n"
fi

# 8. Cópia Atômica para o Google Drive
printf "  • Sincronizando com o Cloud (%s)..." "$DEST_REPO_DIR"
if ! cp "$TMP_FINAL" "$DEST_BACKUP" 2>/dev/null; then
    printf "\033[31m FALHA\033[0m\n"
    FAIL=1
    exit 1
fi
printf "\033[32m OK\033[0m\n"

# 9. Cálculo de Checksum SHA-256 e Auditoria
SHA256_HASH=$(sha256sum "$DEST_BACKUP" 2>/dev/null | awk '{print $1}')
BUNDLE_SIZE=$(wc -c < "$DEST_BACKUP" 2>/dev/null | tr -d ' ' || echo "0")

echo "[$TIMESTAMP] COMMIT=$COMMIT_HASH | COMMITS=$TOTAL_COMMITS | SHA256=$SHA256_HASH | SIZE=$BUNDLE_SIZE" >> "$AUDIT_LOG"

# 10. Atualização do Arquivo de Metadados Rápido
IS_ENC_JSON="false"
is_true "$GITGM_ENCRYPTION" && IS_ENC_JSON="true"

cat <<EOF > "$METADATA_FILE"
{
  "repo_name": "$REPO_NAME",
  "commit_hash": "$COMMIT_HASH",
  "commit_msg": "$COMMIT_MSG",
  "commit_date": "$COMMIT_DATE",
  "commit_author": "$COMMIT_AUTHOR",
  "total_commits": $TOTAL_COMMITS,
  "encrypted": $IS_ENC_JSON,
  "sha256": "$SHA256_HASH",
  "bundle_size": $BUNDLE_SIZE,
  "updated_at": "$TIMESTAMP"
}
EOF

# 11. Limpeza de Temporários
rm -f "$TMP_BUNDLE" "$TMP_BUNDLE.gpg" 2>/dev/null || true

printf "\033[32;1m✔ [GitGM] Backup concluído com sucesso e auditado no Cloud!\033[0m\n\n"
exit 0
