#!/usr/bin/env bats
#
# Testes da checagem de segredos (hook "segredos" do hooks.gitconfig).
# Cada teste usa um HOME e um gitconfig global temporários: a configuração
# real da máquina não é lida nem alterada.
#
# Os segredos falsos são montados em tempo de execução, para que este arquivo
# não contenha nada que pareça um segredo.
#
# Rodar: bats git/tests

# SC2030/SC2031: cada @test já roda num subshell próprio no bats.
# shellcheck disable=SC2030,SC2031

setup() {
  PACOTE="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/.config"
  ln -s "$PACOTE/.config/git" "$HOME/.config/git"

  export GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
  git config --global user.name teste
  git config --global user.email teste@exemplo.invalid
  git config --global init.defaultBranch main
  # shellcheck disable=SC2088  # o til é expandido pelo git, não pelo shell
  git config --global include.path "~/.config/git/hooks.gitconfig"

  REPO="$BATS_TEST_TMPDIR/repo"
  git init -q "$REPO"
  cd "$REPO" || return 1
}

aleatorio() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c "$1"; }
token_github() { printf 'gh%s_%s' p "$(aleatorio 36)"; }
chave_privada() {
  printf -- '-----BEGIN RSA %s KEY-----\n' PRIVATE
  head -c 600 /dev/urandom | base64
  printf -- '-----END RSA %s KEY-----\n' PRIVATE
}

# PATH sem nenhum diretório que tenha o gitleaks.
sem_gitleaks() {
  local d novo=""
  IFS=: read -ra dirs <<<"$PATH"
  for d in "${dirs[@]}"; do
    [ -x "$d/gitleaks" ] || novo="${novo:+$novo:}$d"
  done
  export PATH="$novo"
}

precisa_gitleaks() { command -v gitleaks >/dev/null || skip "gitleaks não instalado"; }

primeiro_commit() { echo inicio > leiame; git add leiame; git commit -q -m inicio; }

# ─── Com gitleaks ────────────────────────────────────────────────────

@test "commit sem segredo passa" {
  primeiro_commit
  echo "texto comum" > a.txt
  git add a.txt
  run git commit -m teste
  [ "$status" -eq 0 ]
}

@test "gitleaks: token staged bloqueia e o valor não aparece" {
  precisa_gitleaks
  primeiro_commit
  tok=$(token_github)
  echo "const t = \"$tok\"" > config.js
  git add config.js
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"possível segredo"* ]]
  [[ "$output" != *"$tok"* ]]
}

@test "gitleaks: chave privada staged bloqueia" {
  precisa_gitleaks
  primeiro_commit
  chave_privada > id.pem
  git add id.pem
  run git commit -m teste
  [ "$status" -ne 0 ]
}

@test "gitleaks: primeiro commit do repo também é verificado" {
  precisa_gitleaks
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
}

@test "gitleaks: 'gitleaks:allow' libera a linha" {
  precisa_gitleaks
  primeiro_commit
  echo "t = \"$(token_github)\" # gitleaks:allow" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -eq 0 ]
}

@test "gitleaks com erro: avisa e usa a checagem em shell" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\nexit 7\n' > "$BATS_TEST_TMPDIR/bin/gitleaks"
  chmod +x "$BATS_TEST_TMPDIR/bin/gitleaks"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  primeiro_commit
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"gitleaks falhou (código 7)"* ]]
  [[ "$output" == *"a.py:1  (github-token)"* ]]
}

# ─── Sem gitleaks (checagem em shell) ────────────────────────────────

@test "shell: avisa que o gitleaks falta e bloqueia token" {
  sem_gitleaks
  primeiro_commit
  tok=$(token_github)
  printf 'x\ny\nconst t = "%s"\n' "$tok" > config.js
  git add config.js
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"gitleaks não instalado"* ]]
  [[ "$output" == *"config.js:3  (github-token)"* ]]
  [[ "$output" != *"$tok"* ]]
}

@test "shell: chave privada, URL com senha e senha literal bloqueiam" {
  sem_gitleaks
  primeiro_commit
  chave_privada > id.pem
  echo "db = postgres://app:$(aleatorio 12)@banco:5432/x" > a.conf
  echo "Password = \"$(aleatorio 12)\"" > b.py
  git add id.pem a.conf b.py
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"id.pem:1  (chave-privada)"* ]]
  [[ "$output" == *"a.conf:1  (url-com-senha)"* ]]
  [[ "$output" == *"b.py:1  (senha-literal)"* ]]
}

@test "shell: nome de arquivo com espaço e acento aparece na mensagem" {
  sem_gitleaks
  primeiro_commit
  mkdir "minha pasta"
  echo "t = \"$(token_github)\"" > "minha pasta/configuração.py"
  git add "minha pasta"
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"minha pasta/configuração.py:1  (github-token)"* ]]
}

@test "shell: 'gitleaks:allow' libera a linha" {
  sem_gitleaks
  primeiro_commit
  echo "t = \"$(token_github)\" # gitleaks:allow" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -eq 0 ]
}

@test "shell: código comum não gera falso positivo" {
  sem_gitleaks
  primeiro_commit
  cat > a.go <<'EOF'
package main

func login(password string) error {
	token := os.Getenv("TOKEN")
	url := "https://exemplo.com/api"
	return check(password, token, url)
}
EOF
  git add a.go
  run git commit -m teste
  [ "$status" -eq 0 ]
}

# ─── Comportamentos gerais ───────────────────────────────────────────

@test "só o que está staged conta" {
  primeiro_commit
  echo "texto comum" > a.txt
  git add a.txt
  echo "t = \"$(token_github)\"" >> a.txt
  run git commit -m teste
  [ "$status" -eq 0 ]
}

@test "remover uma linha com segredo não bloqueia" {
  primeiro_commit
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  git commit -q --no-verify -m "segredo antigo"
  : > a.py
  git add a.py
  run git commit -m "remove segredo"
  [ "$status" -eq 0 ]
}

@test "hook.segredos.enabled=false desliga a checagem no repo" {
  primeiro_commit
  git config --local hook.segredos.enabled false
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -eq 0 ]
}
