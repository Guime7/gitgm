import os
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional
import pytest


@pytest.fixture(scope="session")
def sh_executable() -> str:
    """Localiza o executável sh do Git for Windows ou sistema."""
    possible_paths = [
        r"C:\Program Files\Git\bin\sh.exe",
        r"C:\Program Files\Git\usr\bin\sh.exe",
        r"C:\Program Files (x86)\Git\bin\sh.exe",
        r"C:\Program Files (x86)\Git\usr\bin\sh.exe",
        os.path.expandvars(r"%LOCALAPPDATA%\Programs\Git\bin\sh.exe"),
        os.path.expandvars(r"%LOCALAPPDATA%\Programs\Git\usr\bin\sh.exe"),
    ]
    for p in possible_paths:
        if os.path.isfile(p):
            return p

    sh_found = shutil.which("sh")
    if sh_found:
        return sh_found

    raise RuntimeError("Não foi possível localizar o executável sh.exe do Git for Windows.")


@pytest.fixture(scope="session")
def gitgm_script_path() -> Path:
    """Retorna o caminho absoluto do script principal gitgm.sh."""
    root_dir = Path(__file__).resolve().parent.parent
    script = root_dir / "gitgm.sh"
    if not script.is_file():
        raise RuntimeError(f"Script gitgm.sh não encontrado em: {script}")
    return script


@dataclass
class GitGMSandbox:
    root: Path
    workspace: Path
    workspace_2: Path
    remotes_dir: Path
    cloud_dir: Path
    passphrase_file: Path
    config_file: Path
    home_dir: Path
    env: Dict[str, str]
    sh_exe: str
    gitgm_script: Path

    def run_gitgm(
        self,
        *args: str,
        cwd: Optional[Path] = None,
        check: bool = False,
    ) -> subprocess.CompletedProcess:
        """Executa um comando gitgm dentro do sandbox."""
        cmd = [self.sh_exe, str(self.gitgm_script), *args]
        return subprocess.run(
            cmd,
            cwd=str(cwd or self.workspace),
            env=self.env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=check,
        )

    def run_git(
        self,
        *args: str,
        cwd: Optional[Path] = None,
        check: bool = False,
    ) -> subprocess.CompletedProcess:
        """Executa um comando git puro dentro do workspace."""
        cmd = ["git", *args]
        return subprocess.run(
            cmd,
            cwd=str(cwd or self.workspace),
            env=self.env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=check,
        )


import uuid


@pytest.fixture
def sandbox(sh_executable: str, gitgm_script_path: Path) -> GitGMSandbox:
    """Cria um ambiente sandbox 100% isolado dentro da pasta tests com prefixo _tmp_."""
    tests_dir = Path(__file__).resolve().parent
    unique_id = f"_tmp_sandbox_{uuid.uuid4().hex[:8]}"
    sandbox_root = tests_dir / unique_id

    workspace = sandbox_root / "workspace"
    workspace_2 = sandbox_root / "workspace_2"
    remotes_dir = sandbox_root / "remotes"
    cloud_dir = sandbox_root / "cloud"
    home_dir = sandbox_root / ".gitgm_home"
    passphrase_file = home_dir / "passphrase"
    config_file = home_dir / "config"

    workspace.mkdir(parents=True, exist_ok=True)
    workspace_2.mkdir(parents=True, exist_ok=True)
    remotes_dir.mkdir(parents=True, exist_ok=True)
    cloud_dir.mkdir(parents=True, exist_ok=True)
    home_dir.mkdir(parents=True, exist_ok=True)

    # Injeta caminhos do Git no PATH do subprocesso para garantir DLLs do MSYS2
    env = os.environ.copy()
    git_paths = [
        r"C:\Program Files\Git\usr\bin",
        r"C:\Program Files\Git\bin",
        r"C:\Program Files\Git\cmd",
    ]
    current_path = env.get("PATH", "")
    valid_git_paths = [p for p in git_paths if os.path.isdir(p)]
    if valid_git_paths:
        env["PATH"] = ";".join(valid_git_paths) + ";" + current_path

    # Normaliza caminhos em formato POSIX para o GitGM
    def to_posix(p: Path) -> str:
        return str(p.resolve()).replace("\\", "/")

    # Isolamento absoluto: redireciona HOME, USERPROFILE, GNUPGHOME e Git configs
    env["HOME"] = to_posix(home_dir)
    env["USERPROFILE"] = str(home_dir.resolve())
    env["GITGM_HOME_DIR"] = to_posix(home_dir)
    env["GITGM_CONFIG_FILE"] = to_posix(config_file)
    env["GITGM_CLOUD_DIR"] = to_posix(cloud_dir)
    env["GITGM_REMOTES_DIR"] = to_posix(remotes_dir)
    env["GITGM_PASS_FILE"] = to_posix(passphrase_file)
    env["GIT_CONFIG_GLOBAL"] = to_posix(home_dir / ".gitconfig")
    env["NO_COLOR"] = "1"

    # Configuração de usuário Git padrão no sandbox
    env["GIT_AUTHOR_NAME"] = "GitGM Tester"
    env["GIT_AUTHOR_EMAIL"] = "tester@gitgm.local"
    env["GIT_COMMITTER_NAME"] = "GitGM Tester"
    env["GIT_COMMITTER_EMAIL"] = "tester@gitgm.local"

    sb = GitGMSandbox(
        root=sandbox_root,
        workspace=workspace,
        workspace_2=workspace_2,
        remotes_dir=remotes_dir,
        cloud_dir=cloud_dir,
        passphrase_file=passphrase_file,
        config_file=config_file,
        home_dir=home_dir,
        env=env,
        sh_exe=sh_executable,
        gitgm_script=gitgm_script_path,
    )

    yield sb

    # Limpeza total de todos os repositórios e pastas temporárias do teste
    def remove_readonly(func, path, excinfo):
        import stat
        os.chmod(path, stat.S_IWRITE)
        func(path)

    shutil.rmtree(sandbox_root, onerror=remove_readonly, ignore_errors=False)
