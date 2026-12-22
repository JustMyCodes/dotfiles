# shellcheck shell=bash
# Funções comuns aos testes das checagens. Carregar com "load comum".
#
# Cada teste usa um HOME e um gitconfig global temporários: a configuração
# real da máquina não é lida nem alterada. Os segredos falsos são montados em
# tempo de execução, para que os testes não contenham nada que pareça segredo.

# HOME temporário com link para o .config/git do package, gitconfig global
# temporário incluindo o hooks.gitconfig e um repo vazio em $REPO (cwd).
preparar_ambiente() {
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

  # Listas do termos-push: sem elas, todo envio seria bloqueado.
  LISTAS="$HOME/.config/termos-internos"
  mkdir -p "$LISTAS"
  printf '# comentário\n\nacmecorp\nacme\\.intra\n' > "$LISTAS/termos"
  printf '# comentário\ngit.acme.intra\n' > "$LISTAS/destinos"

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

# PATH sem nenhum diretório que tenha o betterleaks.
sem_betterleaks() {
  local d novo=""
  IFS=: read -ra dirs <<<"$PATH"
  for d in "${dirs[@]}"; do
    [ -x "$d/betterleaks" ] || novo="${novo:+$novo:}$d"
  done
  export PATH="$novo"
}

precisa_betterleaks() {
  command -v betterleaks >/dev/null || skip "betterleaks não instalado"
  command -v jq >/dev/null || skip "jq não instalado"
}

primeiro_commit() { echo inicio > leiame; git add leiame; git commit -q -m inicio; }

# Confere se a saída lista "arquivo:linha   motivo" (espaços variam com o alinhamento).
# shellcheck disable=SC2154  # $output vem do "run" do bats
achou() { printf '%s\n' "$output" | tr -s ' ' | grep -qF "$1 $2"; }
