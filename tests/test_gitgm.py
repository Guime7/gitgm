import hashlib
import json
import os
import shutil
import subprocess
from pathlib import Path
import pytest
from conftest import GitGMSandbox


class TestGitGMSuite:
    """Suíte de Testes Abrangente do GitGM em Python / Pytest."""

    # --------------------------------------------------------------------------
    # 1. Setup & Configuração
    # --------------------------------------------------------------------------

    def test_setup_generates_config_and_secure_passphrase(self, sandbox: GitGMSandbox):
        """Valida se o setup cria o arquivo de config, chave GPG e pastas necessárias."""
        res = sandbox.run_gitgm(
            "setup",
            "--cloud-dir", str(sandbox.cloud_dir).replace("\\", "/"),
            "--remotes-dir", str(sandbox.remotes_dir).replace("\\", "/"),
            "--pass-file", str(sandbox.passphrase_file).replace("\\", "/"),
            "--non-interactive",
        )
        assert res.returncode == 0, f"Setup falhou: {res.stderr}\n{res.stdout}"

        # 1. Verifica arquivo de senha
        assert sandbox.passphrase_file.is_file(), "Arquivo de senha não foi criado"
        passphrase = sandbox.passphrase_file.read_text(encoding="utf-8").strip()
        assert len(passphrase) >= 32, "Senha gerada deve ter alta entropia (>= 32 caracteres)"

        # 2. Verifica arquivo de configuração
        assert sandbox.config_file.is_file(), "Arquivo de configuração não foi criado"
        config_content = sandbox.config_file.read_text(encoding="utf-8")
        assert "GITGM_CLOUD_DIR=" in config_content
        assert "GITGM_REMOTES_DIR=" in config_content
        assert "GITGM_PASS_FILE=" in config_content
        assert 'GITGM_ENCRYPTION="true"' in config_content
        assert 'GITGM_USE_PASS_FILE="true"' in config_content
        assert 'GITGM_CIPHER="AES256"' in config_content

        # 3. Verifica diretórios
        assert sandbox.remotes_dir.is_dir(), "Diretório de remotes deve existir"
        assert sandbox.cloud_dir.is_dir(), "Diretório de cloud deve existir"

    def test_setup_no_encryption_and_plain_bundle_workflow(self, sandbox: GitGMSandbox):
        """Valida setup com criptografia desabilitada, push de .bundle direto, verify e clone."""
        res_setup = sandbox.run_gitgm(
            "setup",
            "--cloud-dir", str(sandbox.cloud_dir).replace("\\", "/"),
            "--remotes-dir", str(sandbox.remotes_dir).replace("\\", "/"),
            "--no-encrypt",
            "--non-interactive",
        )
        assert res_setup.returncode == 0, f"Setup falhou: {res_setup.stderr}\n{res_setup.stdout}"

        # 1. Configuração salva corretamente
        config_content = sandbox.config_file.read_text(encoding="utf-8")
        assert 'GITGM_ENCRYPTION="false"' in config_content
        assert 'GITGM_USE_PASS_FILE="false"' in config_content

        # 2. Não cria arquivo de senha
        assert not sandbox.passphrase_file.exists(), "Arquivo de senha não deve ser criado quando criptografia é desativada"

        # 3. Inicializa repositório
        sandbox.run_gitgm("init", "app-sem-cripto", check=True)

        # 4. Cria arquivo e faz push
        (sandbox.workspace / "index.js").write_text("console.log('Sem cripto');\n", encoding="utf-8")
        sandbox.run_git("add", "index.js", check=True)
        sandbox.run_git("commit", "-m", "feat: inicial sem cripto", check=True)
        res_push = sandbox.run_git("push", "origin", "main")
        assert res_push.returncode == 0, f"Push falhou: {res_push.stderr}\n{res_push.stdout}"

        # 5. Verifica se gerou .bundle puro no Cloud
        cloud_repo_dir = sandbox.cloud_dir / "app-sem-cripto"
        bundle_file = cloud_repo_dir / "app-sem-cripto.bundle"
        assert bundle_file.is_file(), f"Bundle direto não encontrado em: {bundle_file}"
        assert not (cloud_repo_dir / "app-sem-cripto.bundle.gpg").exists(), "Não deve gerar .bundle.gpg quando desativado"

        # 6. Verifica metadata.json
        meta_file = cloud_repo_dir / "metadata.json"
        assert meta_file.is_file()
        meta_data = json.loads(meta_file.read_text(encoding="utf-8"))
        assert meta_data["encrypted"] is False
        assert meta_data["repo_name"] == "app-sem-cripto"

        # 7. Executa gitgm verify no bundle direto
        res_verify = sandbox.run_gitgm("verify", "app-sem-cripto")
        assert res_verify.returncode == 0, f"Verify falhou: {res_verify.stderr}\n{res_verify.stdout}"
        assert "100% íntegro" in res_verify.stdout or "SUCESSO" in res_verify.stdout

        # 8. Executa gitgm clone a partir do bundle direto
        res_clone = sandbox.run_gitgm(
            "clone", "app-sem-cripto", str(sandbox.workspace_2).replace("\\", "/"),
            "--force",
            cwd=sandbox.root
        )
        assert res_clone.returncode == 0, f"Clone falhou: {res_clone.stderr}\n{res_clone.stdout}"
        assert (sandbox.workspace_2 / "index.js").is_file()
        assert (sandbox.workspace_2 / "index.js").read_text(encoding="utf-8") == "console.log('Sem cripto');\n"

    def test_setup_encryption_enabled_no_pass_file(self, sandbox: GitGMSandbox):
        """Valida setup com criptografia ativada porém sem arquivo de senha (solicitação interativa no GPG)."""
        res_setup = sandbox.run_gitgm(
            "setup",
            "--cloud-dir", str(sandbox.cloud_dir).replace("\\", "/"),
            "--remotes-dir", str(sandbox.remotes_dir).replace("\\", "/"),
            "--encrypt",
            "--no-pass-file",
            "--non-interactive",
        )
        assert res_setup.returncode == 0, f"Setup falhou: {res_setup.stderr}\n{res_setup.stdout}"

        config_content = sandbox.config_file.read_text(encoding="utf-8")
        assert 'GITGM_ENCRYPTION="true"' in config_content
        assert 'GITGM_USE_PASS_FILE="false"' in config_content
        assert not sandbox.passphrase_file.exists(), "Arquivo de senha não deve ser criado com --no-pass-file"

    def test_config_get_and_set(self, sandbox: GitGMSandbox):
        """Valida alteração e consulta de chaves de configuração."""
        # 1. Setup inicial
        sandbox.run_gitgm("setup", "--non-interactive", check=True)

        # 2. Set cipher
        res_set = sandbox.run_gitgm("config", "set", "cipher", "AES256")
        assert res_set.returncode == 0

        # 3. Get cipher
        res_get = sandbox.run_gitgm("config", "get", "cipher")
        assert res_get.returncode == 0
        assert res_get.stdout.strip() == "AES256"

        # 4. List config
        res_list = sandbox.run_gitgm("config", "list")
        assert res_list.returncode == 0
        assert "GITGM_CLOUD_DIR" in res_list.stdout
        assert "GITGM_PASS_FILE" in res_list.stdout

    # --------------------------------------------------------------------------
    # 2. Inicialização de Repositório e Hook
    # --------------------------------------------------------------------------

    def test_init_creates_bare_repo_and_installs_hook(self, sandbox: GitGMSandbox):
        """Valida criação do servidor Bare local, hook post-receive e remote origin."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)

        # Executa gitgm init dentro do workspace
        res_init = sandbox.run_gitgm("init", "meu-app", "-b", "main")
        assert res_init.returncode == 0, f"Init falhou: {res_init.stderr}\n{res_init.stdout}"

        # 1. Bare repo criado
        bare_dir = sandbox.remotes_dir / "meu-app.git"
        assert bare_dir.is_dir(), "Bare repo meu-app.git não foi criado"
        assert (bare_dir / "HEAD").is_file(), "HEAD do bare repo não foi inicializado"

        # 2. Hook instalado
        hook_file = bare_dir / "hooks" / "post-receive"
        assert hook_file.is_file(), "Hook post-receive não foi instalado"

        # 3. Workspace configurado com origin
        res_remote = sandbox.run_git("remote", "get-url", "origin")
        assert res_remote.returncode == 0
        posix_bare = str(bare_dir.resolve()).replace("\\", "/")
        assert posix_bare in res_remote.stdout.replace("\\", "/")

    # --------------------------------------------------------------------------
    # 3. Push, Criptografia GPG, Auditoria SHA-256 e Metadados
    # --------------------------------------------------------------------------

    def test_push_generates_encrypted_bundle_and_audit_log(self, sandbox: GitGMSandbox):
        """Valida se o git push aciona o hook, criptografa em AES-256 e grava audit.log e metadata.json."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "meu-app", check=True)

        # Cria arquivo no workspace e realiza commit
        main_py = sandbox.workspace / "main.py"
        main_py.write_text("print('Hello GitGM!')\n", encoding="utf-8")
        sandbox.run_git("add", "main.py", check=True)
        sandbox.run_git("commit", "-m", "feat: adiciona main.py inicial", check=True)

        # Obtém hash do commit atual
        res_hash = sandbox.run_git("rev-parse", "HEAD", check=True)
        commit_hash = res_hash.stdout.strip()

        # Executa push
        res_push = sandbox.run_git("push", "origin", "main")
        assert res_push.returncode == 0, f"Push falhou: {res_push.stderr}\n{res_push.stdout}"

        # 1. Validação do Bundle Criptografado no Cloud
        cloud_repo_dir = sandbox.cloud_dir / "meu-app"
        bundle_gpg = cloud_repo_dir / "meu-app.bundle.gpg"
        assert bundle_gpg.is_file(), f"Bundle criptografado não encontrado em: {bundle_gpg}"
        assert bundle_gpg.stat().st_size > 0, "Bundle criptografado está vazio"

        # 2. Validação do Checksum SHA-256 contra o audit.log
        audit_log = cloud_repo_dir / "audit.log"
        assert audit_log.is_file(), "audit.log não foi gerado no Cloud"
        log_content = audit_log.read_text(encoding="utf-8")

        # Calcula SHA256 real do arquivo .bundle.gpg
        sha256_real = hashlib.sha256(bundle_gpg.read_bytes()).hexdigest()
        assert sha256_real in log_content, "SHA-256 do arquivo bundle.gpg não confere com o audit.log"
        assert commit_hash in log_content, "Hash do commit não consta no audit.log"

        # 3. Validação do metadata.json
        meta_file = cloud_repo_dir / "metadata.json"
        assert meta_file.is_file(), "metadata.json não foi gerado no Cloud"
        meta_data = json.loads(meta_file.read_text(encoding="utf-8"))
        assert meta_data["repo_name"] == "meu-app"
        assert meta_data["commit_hash"] == commit_hash
        assert meta_data["commit_msg"] == "feat: adiciona main.py inicial"
        assert meta_data["sha256"] == sha256_real
        assert meta_data["bundle_size"] > 0
        assert meta_data["total_commits"] >= 1

    # --------------------------------------------------------------------------
    # 4. Listagem e Diagnóstico de Status
    # --------------------------------------------------------------------------

    def test_list_and_status_commands(self, sandbox: GitGMSandbox):
        """Valida gitgm list (tabela e JSON) e gitgm status."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "projeto-alpha", check=True)

        # 1. gitgm list tabular
        res_list = sandbox.run_gitgm("list")
        assert res_list.returncode == 0
        assert "projeto-alpha" in res_list.stdout
        assert "sim" in res_list.stdout

        # 2. gitgm list --json
        res_json = sandbox.run_gitgm("list", "--json")
        assert res_json.returncode == 0
        items = json.loads(res_json.stdout)
        assert isinstance(items, list)
        found = [it for it in items if it.get("name") == "projeto-alpha"]
        assert len(found) == 1
        assert found[0]["has_local_bare"] == "sim"
        assert found[0]["has_cloud_backup"] == "sim"

        # 3. gitgm status
        res_status = sandbox.run_gitgm("status", "projeto-alpha")
        assert res_status.returncode == 0
        assert "Workspace Local" in res_status.stdout
        assert "Bare Repository" in res_status.stdout
        assert "Backup no Cloud" in res_status.stdout or "Backup Criptografado" in res_status.stdout

    # --------------------------------------------------------------------------
    # 5. Verificação de Integridade (Verify) e Decodificação GPG
    # --------------------------------------------------------------------------

    def test_verify_subcommand_validates_integrity(self, sandbox: GitGMSandbox):
        """Valida se o comando gitgm verify checa SHA256 e descriptografia."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "projeto-beta", check=True)

        # Realiza commit e push para criar o backup
        test_file = sandbox.workspace / "test.txt"
        test_file.write_text("teste de integridade\n", encoding="utf-8")
        sandbox.run_git("add", "test.txt", check=True)
        sandbox.run_git("commit", "-m", "chore: teste integridade", check=True)
        sandbox.run_git("push", "origin", "main", check=True)

        # 1. Verifica repositório específico
        res_verify = sandbox.run_gitgm("verify", "projeto-beta")
        assert res_verify.returncode == 0
        assert "100% íntegro" in res_verify.stdout or "SUCESSO" in res_verify.stdout

        # 2. Verifica todos
        res_verify_all = sandbox.run_gitgm("verify", "--all")
        assert res_verify_all.returncode == 0

        # 3. Simula corrupção de bundle e testa falha
        bundle_gpg = sandbox.cloud_dir / "projeto-beta" / "projeto-beta.bundle.gpg"
        bundle_gpg.write_bytes(b"LIXO_CORROMPIDO_INVALIDO")
        res_corrupt = sandbox.run_gitgm("verify", "projeto-beta")
        assert res_corrupt.returncode != 0, "Verify deveria falhar para bundle corrompido"

    # --------------------------------------------------------------------------
    # 6. Restauração e Clonagem (Clone)
    # --------------------------------------------------------------------------

    def test_clone_restores_complete_project_from_cloud(self, sandbox: GitGMSandbox):
        """Valida restauração do repositório a partir do Cloud em uma nova pasta de trabalho."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "projeto-clone", check=True)

        # Cria arquivos e múltiplos commits no workspace 1
        (sandbox.workspace / "app.py").write_text("print('v1')", encoding="utf-8")
        (sandbox.workspace / "data.json").write_text('{"status": "ok"}', encoding="utf-8")
        sandbox.run_git("add", ".", check=True)
        sandbox.run_git("commit", "-m", "feat: versao 1 do app", check=True)
        sandbox.run_git("push", "origin", "main", check=True)

        # Clona no workspace 2
        res_clone = sandbox.run_gitgm(
            "clone", "projeto-clone", str(sandbox.workspace_2).replace("\\", "/"),
            "--force",
            cwd=sandbox.root
        )
        assert res_clone.returncode == 0, f"Clone falhou: {res_clone.stderr}\n{res_clone.stdout}"

        # 1. Valida arquivos restaurados
        assert (sandbox.workspace_2 / "app.py").is_file()
        assert (sandbox.workspace_2 / "app.py").read_text(encoding="utf-8") == "print('v1')"
        assert (sandbox.workspace_2 / "data.json").is_file()

        # 2. Valida histórico Git
        res_log = sandbox.run_git("log", "-1", "--pretty=format:%s", cwd=sandbox.workspace_2)
        assert res_log.returncode == 0
        assert res_log.stdout.strip() == "feat: versao 1 do app"

        # 3. Valida remote origin no workspace clonado
        res_origin = sandbox.run_git("remote", "get-url", "origin", cwd=sandbox.workspace_2)
        assert res_origin.returncode == 0
        assert "projeto-clone.git" in res_origin.stdout

    # --------------------------------------------------------------------------
    # 7. Push a partir do Workspace Clonado Sincroniza Bare e Cloud
    # --------------------------------------------------------------------------

    def test_push_from_cloned_workspace_updates_cloud(self, sandbox: GitGMSandbox):
        """Valida que pushes vindos de clones atualizam o backup e logs de auditoria."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "projeto-sync", check=True)

        # Commit inicial no workspace 1
        (sandbox.workspace / "arquivo.txt").write_text("linha 1\n", encoding="utf-8")
        sandbox.run_git("add", "arquivo.txt", check=True)
        sandbox.run_git("commit", "-m", "feat: linha 1", check=True)
        sandbox.run_git("push", "origin", "main", check=True)

        # Clona no workspace 2
        sandbox.run_gitgm("clone", "projeto-sync", str(sandbox.workspace_2).replace("\\", "/"), "--force", check=True)

        # Modifica no workspace 2 e envia novo push
        (sandbox.workspace_2 / "arquivo.txt").write_text("linha 1\nlinha 2\n", encoding="utf-8")
        sandbox.run_git("add", "arquivo.txt", cwd=sandbox.workspace_2, check=True)
        sandbox.run_git("commit", "-m", "feat: linha 2 via clone", cwd=sandbox.workspace_2, check=True)
        res_push2 = sandbox.run_git("push", "origin", "main", cwd=sandbox.workspace_2)
        assert res_push2.returncode == 0

        # Valida que o audit.log tem 2 commits registrados
        audit_log = sandbox.cloud_dir / "projeto-sync" / "audit.log"
        lines = [l for l in audit_log.read_text(encoding="utf-8").splitlines() if l.strip()]
        assert len(lines) >= 2, f"Esperado ao menos 2 registros no audit.log, obtido: {lines}"

        # Valida que o workspace 1 consegue fazer pull das alterações
        res_pull = sandbox.run_git("pull", "origin", "main", cwd=sandbox.workspace)
        assert res_pull.returncode == 0
        assert (sandbox.workspace / "arquivo.txt").read_text(encoding="utf-8") == "linha 1\nlinha 2\n"

    # --------------------------------------------------------------------------
    # 8. Troca de Senha e Re-criptografia em Lote (Passwd --reencrypt-all)
    # --------------------------------------------------------------------------

    def test_passwd_rekey_reencrypts_all_bundles(self, sandbox: GitGMSandbox):
        """Valida se o passwd com --reencrypt-all atualiza a chave e re-criptografa os bundles existentes."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "repo-rekey", check=True)

        (sandbox.workspace / "segredo.txt").write_text("dados confidenciais\n", encoding="utf-8")
        sandbox.run_git("add", "segredo.txt", check=True)
        sandbox.run_git("commit", "-m", "feat: commit para rekey", check=True)
        sandbox.run_git("push", "origin", "main", check=True)

        bundle_path = sandbox.cloud_dir / "repo-rekey" / "repo-rekey.bundle.gpg"
        sha_antigo = hashlib.sha256(bundle_path.read_bytes()).hexdigest()

        # Executa troca de senha com re-criptografia em lote
        nova_senha = "NovaSenhaUltraSecreta2026!#$%"
        res_passwd = sandbox.run_gitgm(
            "passwd",
            "--new-pass", nova_senha,
            "--reencrypt-all"
        )
        assert res_passwd.returncode == 0, f"Passwd falhou: {res_passwd.stderr}\n{res_passwd.stdout}"

        # 1. Arquivo de senha foi atualizado com a nova senha
        assert sandbox.passphrase_file.read_text(encoding="utf-8").strip() == nova_senha

        # 2. Bundle foi re-criptografado e gerou novo checksum SHA-256
        sha_novo = hashlib.sha256(bundle_path.read_bytes()).hexdigest()
        assert sha_novo != sha_antigo, "O checksum do bundle deveria ter mudado após a re-criptografia"

        # 3. audit.log registra o evento KEY_ROTATION
        audit_log = sandbox.cloud_dir / "repo-rekey" / "audit.log"
        assert "KEY_ROTATION" in audit_log.read_text(encoding="utf-8")

        # 4. gitgm verify passa com sucesso com a nova senha
        res_verify = sandbox.run_gitgm("verify", "repo-rekey")
        assert res_verify.returncode == 0

    # --------------------------------------------------------------------------
    # 9. Exclusão Segura e Limpeza (Delete / RM)
    # --------------------------------------------------------------------------

    def test_delete_repository_cleans_bare_and_cloud(self, sandbox: GitGMSandbox):
        """Valida se o delete remove o Bare remoto e o Cloud mantendo a pasta de trabalho intacta."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "repo-para-deletar", check=True)

        bare_dir = sandbox.remotes_dir / "repo-para-deletar.git"
        cloud_dir = sandbox.cloud_dir / "repo-para-deletar"

        assert bare_dir.is_dir()
        assert cloud_dir.is_dir()

        # Executa delete com --force
        res_del = sandbox.run_gitgm("delete", "repo-para-deletar", "--force")
        assert res_del.returncode == 0

        # Bare e Cloud devem sumir
        assert not bare_dir.exists(), "Bare repo ainda existe após delete"
        assert not cloud_dir.exists(), "Pasta no Cloud ainda existe após delete"

        # Workspace local de código deve continuar existindo (segurança contra perda de código)
        assert sandbox.workspace.is_dir(), "Workspace local não deve ser apagado pelo delete"

    # --------------------------------------------------------------------------
    # 10. Tratamento de Erro no Hook post-receive (Push Falha se Cloud Inacessível)
    # --------------------------------------------------------------------------

    def test_hook_failure_causes_push_to_fail_with_error(self, sandbox: GitGMSandbox):
        """Valida que falha no backup do hook post-receive emite erro explícito no git push."""
        sandbox.run_gitgm("setup", "--non-interactive", check=True)
        sandbox.run_gitgm("init", "repo-falha", check=True)

        # Remove arquivo de senha para forçar erro crítico no hook durante o push
        sandbox.passphrase_file.unlink(missing_ok=True)

        (sandbox.workspace / "codigo.py").write_text("print('fail')", encoding="utf-8")
        sandbox.run_git("add", "codigo.py", check=True)
        sandbox.run_git("commit", "-m", "feat: commit que vai falhar", check=True)

        # O hook post-receive deve emitir alerta explícito de erro no log retornado ao usuário
        res_push = sandbox.run_git("push", "origin", "main")
        assert "GitGM ERRO" in res_push.stderr or "GitGM ERRO" in res_push.stdout or "FALHOU" in res_push.stderr or "FALHOU" in res_push.stdout
