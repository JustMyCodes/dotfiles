#!/usr/bin/env bats
#
# Testes da checagem de segredos (hook "segredos" do hooks.gitconfig).
# HOME, gitconfig e segredos falsos são temporários: ver comum.bash.
#
# Rodar: bats git/tests

# SC2030/SC2031: cada @test já roda num subshell próprio no bats.
# shellcheck disable=SC2030,SC2031

load comum

setup() { preparar_ambiente; }

# ─── Com betterleaks ─────────────────────────────────────────────────

@test "commit sem segredo passa" {
  primeiro_commit
  echo "texto comum" > a.txt
  git add a.txt
  run git commit -m teste
  [ "$status" -eq 0 ]
}

@test "betterleaks: token staged bloqueia e o valor não aparece" {
  precisa_betterleaks
  primeiro_commit
  tok=$(token_github)
  echo "const t = \"$tok\"" > config.js
  git add config.js
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"possível segredo"* ]]
  achou config.js:1 "Uncovered a GitHub Personal Access Token"
  [[ "$output" != *"$tok"* ]]
  [[ "$output" != *$'\e['* ]]  # sem terminal, sem códigos de cor
}

@test "betterleaks: chave privada staged bloqueia" {
  precisa_betterleaks
  primeiro_commit
  chave_privada > id.pem
  git add id.pem
  run git commit -m teste
  [ "$status" -ne 0 ]
}

@test "betterleaks: primeiro commit do repo também é verificado" {
  precisa_betterleaks
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
}

@test "betterleaks: comentário de liberação não libera a linha" {
  precisa_betterleaks
  primeiro_commit
  echo "t = \"$(token_github)\" # betterleaks:allow gitleaks:allow" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "a.py:1" "Uncovered a GitHub Personal Access Token"
}

@test "betterleaks com erro: avisa e usa a checagem em shell" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\ncat >/dev/null\nexit 7\n' > "$BATS_TEST_TMPDIR/bin/betterleaks"
  chmod +x "$BATS_TEST_TMPDIR/bin/betterleaks"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  primeiro_commit
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"betterleaks falhou (código 7)"* ]]
  achou "a.py:1" github-token
}

# ─── Sem betterleaks (checagem em shell) ─────────────────────────────

@test "shell: avisa que o betterleaks falta e bloqueia token" {
  sem_betterleaks
  primeiro_commit
  tok=$(token_github)
  printf 'x\ny\nconst t = "%s"\n' "$tok" > config.js
  git add config.js
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"betterleaks não instalado"* ]]
  achou "config.js:3" github-token
  [[ "$output" != *"$tok"* ]]
}

@test "shell: chave privada, URL com senha e senha literal bloqueiam" {
  sem_betterleaks
  primeiro_commit
  chave_privada > id.pem
  echo "db = postgres://app:$(aleatorio 12)@banco:5432/x" > a.conf
  echo "Password = \"$(aleatorio 12)\"" > b.py
  git add id.pem a.conf b.py
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "id.pem:1" chave-privada
  achou "a.conf:1" url-com-senha
  achou "b.py:1" senha-literal
}

@test "shell: nome de arquivo com espaço e acento aparece na mensagem" {
  sem_betterleaks
  primeiro_commit
  mkdir "minha pasta"
  echo "t = \"$(token_github)\"" > "minha pasta/configuração.py"
  git add "minha pasta"
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "minha pasta/configuração.py:1" github-token
}

@test "shell: comentário de liberação não libera a linha" {
  sem_betterleaks
  primeiro_commit
  echo "t = \"$(token_github)\" # gitleaks:allow" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
}

@test "shell: código comum não gera falso positivo" {
  sem_betterleaks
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

# ─── As duas checagens juntas ────────────────────────────────────────

@test "junta: senha em português, que o betterleaks não reconhece, bloqueia" {
  precisa_betterleaks
  primeiro_commit
  valor=$(aleatorio 12)
  echo "String senha = \"$valor\";" > A.java
  git add A.java
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "A.java:1" senha-literal
  [[ "$output" != *"$valor"* ]]
}

@test "junta: lista os achados das duas, sem repetir a mesma linha" {
  precisa_betterleaks
  primeiro_commit
  echo "t = \"$(token_github)\"" > "configuração.py"
  echo "String senha = \"$(aleatorio 12)\";" > A.java
  git add -A
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "A.java:1" senha-literal
  achou "configuração.py:1" "Uncovered a GitHub Personal Access Token"
  [ "$(printf '%s\n' "$output" | grep -c '^    ')" -eq 2 ]
}

@test "senha sem aspas em arquivo de configuração bloqueia" {
  primeiro_commit
  echo "db.senha=$(aleatorio 12)" > a.properties
  printf 'banco:\n  senha: %s  # local\n' "$(aleatorio 12)" > b.yaml
  git add -A
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "a.properties:1" senha-config
  achou "b.yaml:2" senha-config
}

@test "senha sem aspas: referência a variável e código não bloqueiam" {
  primeiro_commit
  # shellcheck disable=SC2016  # o ${...} é o texto do arquivo
  printf 'db.senha=${DB_SENHA_LOCAL}\nsenha=\n' > a.properties
  echo 'senha: {{ .Values.senhaBanco }}' > b.yaml
  echo 'senha = obterSenhaDoCofre()' > c.py
  git add -A
  run git commit -m teste
  [ "$status" -eq 0 ]
}

@test "shell: linha com tabulação e atribuição := do Go bloqueiam" {
  sem_betterleaks
  primeiro_commit
  printf 'func x() {\n\tsenha = "%s"\n\tsenha := "%s"\n\tt\t:= "%s"\n}\n' \
    "$(aleatorio 12)" "$(aleatorio 12)" "$(token_github)" > a.go
  git add a.go
  run git commit -m teste
  [ "$status" -ne 0 ]
  achou "a.go:2" senha-literal
  achou "a.go:3" senha-literal
  achou "a.go:4" github-token
}

@test "referência a variável e marcador entre < > não bloqueiam" {
  primeiro_commit
  cat > a.sh <<'EOF'
TOKEN="$GITLAB_TOKEN_CI"
SENHA="${SENHA_DO_BANCO}"
git clone "https://oauth2:${GITLAB_TOKEN}@gitlab.exemplo.com/x.git"
# DB_URL=postgres://<USUARIO>:<SENHA>@banco:5432/x
EOF
  git add a.sh
  run git commit -m teste
  [ "$status" -eq 0 ]
}

# ─── Comportamentos gerais ───────────────────────────────────────────

# Um agente lê a saída do hook: ela não pode ensinar o comando que o desliga.
@test "a dica de falso positivo não mostra como desligar a checagem" {
  primeiro_commit
  echo "t = \"$(token_github)\"" > a.py
  git add a.py
  run git commit -m teste
  [ "$status" -ne 0 ]
  [[ "$output" == *"decisão do desenvolvedor responsável"* ]]
  [[ "$output" != *"enabled"* ]]
}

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
