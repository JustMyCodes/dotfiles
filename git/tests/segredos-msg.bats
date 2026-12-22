#!/usr/bin/env bats
#
# Testes da checagem de segredos na mensagem (hook "segredos-msg" do
# hooks.gitconfig). HOME, gitconfig e segredos falsos são temporários: ver
# comum.bash.
#
# Rodar: bats git/tests

# SC2030/SC2031: cada @test já roda num subshell próprio no bats.
# shellcheck disable=SC2030,SC2031

load comum

setup() {
  preparar_ambiente
  primeiro_commit
  ANTES=$(git rev-parse HEAD)
  echo mais >> "$(git ls-files | head -1)"
  git add -A
  TOK=$(token_github)
}

GITHUB="Uncovered a GitHub Personal Access Token"

# Editor falso: grava $MSG no início do arquivo da mensagem, como alguém que
# digitou acima do texto que o git já colocou ali.
usar_editor() {
  local ed="$BATS_TEST_TMPDIR/editor.sh"
  cat > "$ed" <<'EOF'
#!/bin/sh
{ printf '%s\n' "$MSG"; cat "$1"; } > "$1.novo" && mv "$1.novo" "$1"
EOF
  chmod +x "$ed"
  export GIT_EDITOR="$ed"
}

nada_commitado() { [ "$(git rev-parse HEAD)" = "$ANTES" ]; }

@test "mensagem limpa passa" {
  run git commit -m "feat: algo" -m "corpo comum"
  [ "$status" -eq 0 ]
}

@test "betterleaks: segredo no -m bloqueia antes de criar o commit" {
  precisa_betterleaks
  run git commit -m "feat: algo" -m "token $TOK"
  [ "$status" -ne 0 ]
  [[ "$output" == *"possível segredo na mensagem do commit"* ]]
  achou "(mensagem):3" "$GITHUB"
  [[ "$output" != *"$TOK"* ]]
  nada_commitado
}

@test "betterleaks: segredo digitado no editor bloqueia" {
  precisa_betterleaks
  usar_editor
  MSG="token $TOK" run git commit
  [ "$status" -ne 0 ]
  achou "(mensagem):1" "$GITHUB"
  nada_commitado
}

@test "betterleaks: --amend com segredo bloqueia" {
  precisa_betterleaks
  run git commit --amend -m "feat: algo" -m "token $TOK"
  [ "$status" -ne 0 ]
  nada_commitado
}

@test "linha de comentário do -m também é varrida (é gravada no commit)" {
  run git commit -m "feat: algo" -m "# token $TOK"
  [ "$status" -ne 0 ]
  nada_commitado
}

@test "commit -v: o diff abaixo da tesoura não é varrido" {
  # Segredo no conteúdo staged, com o pre-commit desligado para isolar o teste.
  echo "t = \"$TOK\"" > a.py
  git add a.py
  git config --local hook.segredos.enabled false
  usar_editor
  MSG="feat: limpo" run git commit -v
  [ "$status" -eq 0 ]
  [ "$(git log -1 --format=%s)" = "feat: limpo" ]
}

@test "shell: avisa que o betterleaks falta e bloqueia" {
  sem_betterleaks
  run git commit -m "feat: algo" -m "token $TOK"
  [ "$status" -ne 0 ]
  [[ "$output" == *"betterleaks não instalado"* ]]
  achou "(mensagem):3" github-token
  [[ "$output" != *"$TOK"* ]]
  nada_commitado
}

@test "junta: senha em português na mensagem bloqueia com o betterleaks" {
  precisa_betterleaks
  run git commit -m "feat: algo" -m "senha: '$(aleatorio 12)'"
  [ "$status" -ne 0 ]
  achou "(mensagem):3" senha-literal
  nada_commitado
}

# Um agente lê a saída do hook: ela não pode ensinar o comando que o desliga.
@test "a dica de falso positivo não mostra como desligar a checagem da mensagem" {
  run git commit -m "feat: algo" -m "token $TOK"
  [ "$status" -ne 0 ]
  [[ "$output" == *"decisão do desenvolvedor responsável"* ]]
  [[ "$output" != *"enabled"* ]]
}

@test "hook.segredos-msg.enabled=false desliga a checagem no repo" {
  git config --local hook.segredos-msg.enabled false
  run git commit -m "feat: algo" -m "token $TOK"
  [ "$status" -eq 0 ]
}
