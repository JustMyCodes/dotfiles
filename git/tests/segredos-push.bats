#!/usr/bin/env bats
#
# Testes da checagem de segredos no push (hook "segredos-push" do
# hooks.gitconfig). HOME, gitconfig, remoto e segredos falsos são temporários:
# ver comum.bash. Nenhum remoto real é usado.
#
# Rodar: bats git/tests

# SC2030/SC2031: cada @test já roda num subshell próprio no bats.
# shellcheck disable=SC2030,SC2031

load comum

setup() {
  preparar_ambiente
  REMOTO="$BATS_TEST_TMPDIR/remoto.git"
  git init -q --bare "$REMOTO"
  git remote add origin "$REMOTO"
}

GITHUB="Uncovered a GitHub Personal Access Token"

# Commit com segredo que pula o pre-commit, como faria um agente.
# Guarda o token em $TOK e o commit abreviado em $SHA.
commit_com_segredo() {
  TOK=$(token_github)
  echo "t = \"$TOK\"" > "${1:-a.py}"
  git add "${1:-a.py}"
  git commit -q --no-verify -m "com segredo"
  SHA=$(git rev-parse --short HEAD)
}

commit_limpo() {
  aleatorio 8 >> "${1:-b.txt}"; echo >> "${1:-b.txt}"
  git add "${1:-b.txt}"
  git commit -q -m "limpo"
}

base_no_remoto() { primeiro_commit; git push -q origin main; }

@test "1. commit limpo passa" {
  base_no_remoto
  commit_limpo
  run git push origin main
  [ "$status" -eq 0 ]
}

@test "2 e 10. commit feito com --no-verify é bloqueado sem exibir o segredo" {
  precisa_betterleaks
  base_no_remoto
  commit_com_segredo config.js
  run git push origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"possível segredo nos commits a enviar"* ]]
  achou "$SHA config.js:1" "$GITHUB"
  [[ "$output" != *"$TOK"* ]]
  [[ "$output" != *$'\e['* ]]  # sem terminal, sem códigos de cor
  [ "$(git ls-remote "$REMOTO" refs/heads/main | cut -f1)" != "$(git rev-parse HEAD)" ]
}

@test "3. segredo adicionado e removido no commit seguinte bloqueia (cita o primeiro)" {
  precisa_betterleaks
  base_no_remoto
  commit_com_segredo a.py
  : > a.py; git add a.py; git commit -q -m "remove"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA a.py:1" "$GITHUB"
}

@test "4. branch nova com segredo bloqueia" {
  precisa_betterleaks
  base_no_remoto
  git switch -q -c nova
  commit_com_segredo
  run git push origin nova
  [ "$status" -ne 0 ]
  achou "$SHA a.py:1" "$GITHUB"
}

@test "5. segredo que já está no remoto não bloqueia branch nova limpa" {
  primeiro_commit
  commit_com_segredo
  git push -q --no-verify origin main
  git switch -q -c nova
  commit_limpo
  run git push origin nova
  [ "$status" -eq 0 ]
}

@test "6. apagar branch no remoto passa" {
  base_no_remoto
  git switch -q -c nova
  commit_com_segredo
  git push -q --no-verify origin nova
  run git push origin --delete nova
  [ "$status" -eq 0 ]
}

@test "7. sha remoto desconhecido localmente: varre como branch nova" {
  precisa_betterleaks
  base_no_remoto
  outro="$BATS_TEST_TMPDIR/outro"
  git clone -q "$REMOTO" "$outro"
  (cd "$outro" && commit_limpo && git push -q origin main)
  commit_com_segredo
  run git push --force origin main
  [ "$status" -ne 0 ]
  [[ "$output" != *"não foi possível"* ]]
  achou "$SHA a.py:1" "$GITHUB"
}

@test "8. sem betterleaks: checagem em shell avisa e bloqueia" {
  base_no_remoto
  commit_com_segredo
  sem_betterleaks
  run git push origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"betterleaks não instalado"* ]]
  achou "$SHA a.py:1" github-token
  [[ "$output" != *"$TOK"* ]]
}

@test "9. hook.segredos-push.enabled=false desliga a checagem no repo" {
  base_no_remoto
  commit_com_segredo
  git config --local hook.segredos-push.enabled false
  run git push origin main
  [ "$status" -eq 0 ]
}

# Um agente lê a saída do hook: ela não pode ensinar o comando que o desliga.
@test "17. a dica de falso positivo não mostra como desligar a checagem do push" {
  base_no_remoto
  commit_com_segredo
  run git push origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"decisão do desenvolvedor responsável"* ]]
  [[ "$output" != *"enabled"* ]]
}

@test "11. merge que traz segredo já enviado não bloqueia" {
  base_no_remoto
  git switch -q -c nova
  commit_limpo
  git push -q origin nova
  git switch -q main
  commit_com_segredo
  git push -q --no-verify origin main
  git switch -q nova
  git merge -q --no-edit main
  run git push origin nova
  [ "$status" -eq 0 ]
}

@test "11 (shell). merge que traz segredo já enviado não bloqueia" {
  sem_betterleaks
  base_no_remoto
  git switch -q -c nova
  commit_limpo
  git push -q origin nova
  git switch -q main
  commit_com_segredo
  git push -q --no-verify origin main
  git switch -q nova
  git merge -q --no-edit main
  run git push origin nova
  [ "$status" -eq 0 ]
}

@test "12. push direto para uma URL também é verificado" {
  precisa_betterleaks
  primeiro_commit
  commit_com_segredo
  run git push "$REMOTO" main
  [ "$status" -ne 0 ]
  achou "$SHA a.py:1" "$GITHUB"
}

# Commit sem segredo no conteúdo, com o token no corpo da mensagem (linha 3).
commit_com_segredo_na_mensagem() {
  TOK=$(token_github)
  commit_limpo
  git commit -q --amend --no-verify -m "limpo" -m "token $TOK"
  SHA=$(git rev-parse --short HEAD)
}

@test "13. segredo na mensagem do commit bloqueia sem exibir o valor" {
  precisa_betterleaks
  base_no_remoto
  commit_com_segredo_na_mensagem
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA (mensagem):3" "$GITHUB"
  [[ "$output" != *"$TOK"* ]]
}

@test "13 (shell). segredo na mensagem do commit bloqueia sem exibir o valor" {
  sem_betterleaks
  base_no_remoto
  commit_com_segredo_na_mensagem
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA (mensagem):3" github-token
  [[ "$output" != *"$TOK"* ]]
}

@test "14. outro hook pre-push que lê o stdin antes não esvazia a entrada" {
  precisa_betterleaks
  # Hook registrado antes do include: roda primeiro e consome todo o stdin.
  consome="$BATS_TEST_TMPDIR/consome.sh"
  printf '#!/bin/sh\ncat > "%s/stdin-consome"\n' "$BATS_TEST_TMPDIR" > "$consome"
  chmod +x "$consome"
  { printf '[hook "consome"]\n\tevent = pre-push\n\tcommand = %s\n' "$consome"
    cat "$GIT_CONFIG_GLOBAL"; } > "$BATS_TEST_TMPDIR/gc"
  mv "$BATS_TEST_TMPDIR/gc" "$GIT_CONFIG_GLOBAL"
  [ "$(git hook list pre-push)" = $'consome\nsegredos-push\ntermos-push' ]
  base_no_remoto
  commit_com_segredo
  run git push origin main
  [ "$status" -ne 0 ]
  grep -q "refs/heads/main" "$BATS_TEST_TMPDIR/stdin-consome"
  achou "$SHA a.py:1" "$GITHUB"
}

# Nos dois casos abaixo o próprio git falharia ao enviar os objetos. Por isso o
# script é chamado direto, com a entrada que o git daria: assim o teste mede a
# decisão da checagem, não a do push.
checar_push() {
  "$HOME/.config/git/checks/segredos-push.sh" origin "$REMOTO" \
    <<<"refs/heads/main $1 refs/heads/main $(printf '0%.0s' {1..40})"
}

@test "15. não conseguir listar os commits bloqueia" {
  primeiro_commit
  run checar_push "$(printf '1%.0s' {1..40})"
  [ "$status" -eq 1 ]
  [[ "$output" == *"não foi possível listar os commits a enviar"* ]]
}

@test "16. não conseguir ler um commit bloqueia" {
  sem_betterleaks
  primeiro_commit
  # Sem o blob, o commit ainda é listado, mas o conteúdo dele não abre.
  blob=$(git rev-parse HEAD:leiame)
  rm -f ".git/objects/${blob:0:2}/${blob:2}"
  run checar_push "$(git rev-parse HEAD)"
  [ "$status" -eq 1 ]
  [[ "$output" == *"não foi possível ler o commit $(git rev-parse --short HEAD)"* ]]
}

@test "18. junta: senha em português bloqueia o push e a mesma linha não se repete" {
  precisa_betterleaks
  base_no_remoto
  commit_com_segredo a.py
  primeiro=$SHA
  echo "String senha = \"$(aleatorio 12)\";" > A.java
  git add A.java
  git commit -q --no-verify -m "com senha"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$primeiro a.py:1" "$GITHUB"
  achou "$(git rev-parse --short HEAD) A.java:1" senha-literal
  [ "$(printf '%s\n' "$output" | grep -c '^    ')" -eq 2 ]
}
