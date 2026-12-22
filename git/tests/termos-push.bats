#!/usr/bin/env bats
#
# Testes da checagem de termos internos no push (hook "termos-push" do
# hooks.gitconfig). HOME, listas, gitconfig e remoto são temporários: ver
# comum.bash. Os termos e endereços são fictícios.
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
  primeiro_commit
  git push -q origin main
}

# $1: arquivo; $2: conteúdo; $3: mensagem (opcional)
commitar() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "$2" > "$1"
  git add -A
  git commit -q -m "${3:-mudança}"
  SHA=$(git rev-parse --short=7 HEAD)
}

nao_enviado() { [ "$(git ls-remote "$REMOTO" refs/heads/main | cut -f1)" != "$(git rev-parse HEAD)" ]; }

# Chama o script direto, com a URL dada e a entrada que o git daria: permite
# testar destinos de rede sem acessar nenhum.
checar_destino() {
  "$HOME/.config/git/checks/termos-push.sh" "$1" "$1" \
    <<<"refs/heads/main $(git rev-parse HEAD) refs/heads/main $(git rev-parse origin/main)"
}

@test "sem termo interno passa" {
  commitar a.txt "texto comum"
  run git push origin main
  [ "$status" -eq 0 ]
}

@test "termo no conteúdo bloqueia, sem diferenciar maiúsculas" {
  commitar a.txt "usado no AcmeCorp"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA a.txt:1" "termo interno (acmecorp)"
  nao_enviado
}

@test "termo depois de tabulação bloqueia" {
  commitar a.go "$(printf 'func x() {\n\t\turl := "git.acme.intra"\n}')"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA a.go:2" "termo interno (acme.intra)"
}

@test "termo na mensagem bloqueia" {
  commitar a.txt "texto comum" "feat: move as regras do acmecorp"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA (mensagem):1" "termo interno (acmecorp)"
}

@test "termo no nome do arquivo bloqueia" {
  commitar "docs/ambiente-acmecorp.md" "texto comum"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA docs/ambiente-acmecorp.md:nome" "termo interno (acmecorp)"
}

@test "e-mail interno no autor bloqueia" {
  git config --local user.email fulano@acme.intra
  commitar a.txt "texto comum"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$SHA (autor):1" "termo interno (acme.intra)"
}

@test "termo no nome da branch bloqueia" {
  commitar a.txt "texto comum"
  run git push origin main:refs/heads/ajuste-acmecorp
  [ "$status" -ne 0 ]
  achou "refs/heads/ajuste-acmecorp:nome" "termo interno (acmecorp)"
}

@test "termo na mensagem de tag anotada bloqueia" {
  git tag -a v1 -m "versão do acmecorp"
  run git push origin v1
  [ "$status" -ne 0 ]
  achou "(tag v1):1" "termo interno (acmecorp)"
}

@test "termo adicionado e removido no commit seguinte bloqueia" {
  commitar a.txt "acmecorp"
  primeiro=$SHA
  commitar a.txt "texto comum"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$primeiro a.txt:1" "termo interno (acmecorp)"
}

@test "remover uma linha antiga com o termo passa" {
  commitar a.txt "acmecorp"
  git update-ref refs/remotes/origin/main HEAD  # como se já estivesse no remoto
  commitar a.txt "texto comum"
  run checar_destino git@github.com:pessoa/projeto.git
  [ "$status" -eq 0 ]
}

@test "termo escrito só na resolução de conflito bloqueia" {
  git switch -q -c outra
  commitar a.txt "lado b"
  git switch -q main
  commitar a.txt "lado a"
  git merge -q outra || true
  echo "acmecorp" > a.txt
  git add a.txt
  git commit -q -m "junta"
  run git push origin main
  [ "$status" -ne 0 ]
  achou "$(git rev-parse --short=7 HEAD) a.txt:1" "termo interno (acmecorp)"
}

@test "destino interno não é verificado" {
  commitar a.txt "acmecorp"
  for u in "ssh://git@git.acme.intra:22/x/y.git" "git@git.acme.intra:x/y.git" \
           "https://git.acme.intra/x/y.git" "https://GIT.acme.intra:8443/x.git"; do
    run checar_destino "$u"
    [ "$status" -eq 0 ] || { echo "bloqueou $u"; return 1; }
  done
}

@test "destino externo que imita o interno é verificado" {
  commitar a.txt "acmecorp"
  for u in "git@github.com:x/y.git" "https://github.com/git.acme.intra/y.git" \
           "https://git.acme.intra@github.com/x.git" "https://git.acme.intra.evil.com/x.git" \
           "git.acme.intra@github.com:x/y.git" "github.com:git.acme.intra:x" \
           "https://github.com\\@git.acme.intra/x.git" "/tmp/git.acme.intra:x" \
           "file:///git.acme.intra/x.git"; do
    run checar_destino "$u"
    [ "$status" -eq 1 ] || { echo "passou $u"; return 1; }
  done
}

@test "lista de termos ausente bloqueia destino externo e não o interno" {
  commitar a.txt "texto comum"
  rm "$LISTAS/termos"
  run git push origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"não foi possível ler a lista de termos"* ]]
  run checar_destino git@git.acme.intra:x/y.git
  [ "$status" -eq 0 ]
}

@test "lista de destinos ausente: todo destino é tratado como externo" {
  commitar a.txt "acmecorp"
  rm "$LISTAS/destinos"
  run checar_destino git@git.acme.intra:x/y.git
  [ "$status" -eq 1 ]
}

@test "expressão inválida na lista bloqueia" {
  commitar a.txt "texto comum"
  echo '(aberto' >> "$LISTAS/termos"
  run git push origin main
  [ "$status" -ne 0 ]
}

@test "a dica não mostra como desligar a checagem de termos" {
  commitar a.txt "acmecorp"
  run git push origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"decisão do desenvolvedor responsável"* ]]
  [[ "$output" != *"enabled"* ]]
}

@test "apagar branch no remoto passa" {
  git push -q origin main:refs/heads/velha
  run git push origin --delete velha
  [ "$status" -eq 0 ]
}
