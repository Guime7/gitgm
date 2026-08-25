#!/bin/sh
# ==============================================================================
# GitGM (GitGM) - CLI Principal
# ==============================================================================
set -e

VERSION="1.0.0"
DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$DIR/bin"

show_global_help() {
    cat <<EOF
GitGM - Sistema Pessoal de Backup Seguro de Repositórios Git no Google Drive
Versão: $VERSION

Uso:
  gitgm <comando> [argumentos]
  git gm <comando> [argumentos]

Comandos Principais:
  init [nome]               Inicializa Bare local, vincula remote e ativa o backup no Cloud
  clone <nome> [destino]    Restaura repositório criptografado do Cloud e clona workspace
  delete <nome>             Remove repositório do Bare local e/ou do Cloud (alias: rm)
  list                      Lista repositórios gerenciados e status de sincronia (alias: ls)
  status [nome]             Exibe detalhes de sincronia do workspace, bare e cloud
  backup [nome]             Dispara backup manual imediato no Google Drive
  verify [nome]             Valida integridade SHA-256 e teste de descriptografia

Gerenciamento e Segurança:
  setup                     Assistente de instalação e configuração inicial
  keygen                    Gera nova chave/senha GPG de criptografia
  passwd                    Atualiza a senha GPG com opção de re-criptografia em lote
  audit [nome]              Exibe histórico de auditoria e checksums no Cloud
  config [get|set|list]     Consulta e altera configurações (~/.gitgm/config)

Ajuda e Versão:
  -h, --help                Exibe esta mensagem de ajuda
  -v, --version             Exibe a versão do GitGM

Dica: Para ver a ajuda detalhada de um comando específico, use:
  gitgm <comando> --help
EOF
}

CMD="$1"
[ $# -gt 0 ] && shift || true

case "$CMD" in
    init)
        sh "$BIN_DIR/gitgm-init.sh" "$@"
        ;;
    clone)
        sh "$BIN_DIR/gitgm-clone.sh" "$@"
        ;;
    delete|rm)
        sh "$BIN_DIR/gitgm-delete.sh" "$@"
        ;;
    list|ls)
        sh "$BIN_DIR/gitgm-list.sh" "$@"
        ;;
    status|st)
        sh "$BIN_DIR/gitgm-status.sh" "$@"
        ;;
    backup|sync)
        sh "$BIN_DIR/gitgm-backup.sh" "$@"
        ;;
    verify|check)
        sh "$BIN_DIR/gitgm-verify.sh" "$@"
        ;;
    audit|log)
        sh "$BIN_DIR/gitgm-audit.sh" "$@"
        ;;
    keygen)
        sh "$BIN_DIR/gitgm-passwd.sh" --keygen "$@"
        ;;
    passwd)
        sh "$BIN_DIR/gitgm-passwd.sh" "$@"
        ;;
    setup|install)
        sh "$BIN_DIR/gitgm-setup.sh" "$@"
        ;;
    config)
        sh "$BIN_DIR/gitgm-config.sh" "$@"
        ;;
    -v|--version|version)
        echo "GitGM versão $VERSION"
        ;;
    -h|--help|help|"")
        show_global_help
        ;;
    *)
        echo "GitGM: Comando desconhecido '$CMD'." >&2
        echo "Execute 'gitgm --help' para ver os comandos disponíveis." >&2
        exit 1
        ;;
esac