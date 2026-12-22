#!/usr/bin/env bash
# pre-push: impede que termos internos (nomes de sistemas, endereços, e-mails)
# saiam para um remoto fora dos destinos internos.
#
# As listas ficam FORA deste repositório, porque elas próprias revelariam os
# termos. Em ~/.config/termos-internos/, uma entrada por linha, com "#" no
# começo da linha para comentário:
#   termos    expressões regulares (ERE do awk), em minúsculas
#   destinos  hosts internos, para onde os termos podem ir
#
# Varre, em cada commit que o remoto ainda não tem: linhas adicionadas, nomes de
# arquivo, mensagem, autor e committer. Varre também o nome da ref e a mensagem
# de tag anotada. Arquivo binário não é lido.
#
# Na dúvida, bloqueia: sem a lista de termos, ou se um commit não puder ser
# lido, nada sai para destino externo. Destino não reconhecido é externo.
#
# Falso positivo: desligue a checagem só naquele repo:
#   git config --local hook.termos-push.enabled false

set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"

LISTAS="$HOME/.config/termos-internos"
remoto=${1:-}
url=${2:-}

entradas() { sed -e 's/[[:space:]]*$//' -e '/^[[:space:]]*#/d' -e '/^$/d' "$1"; }

# Host da URL, em minúsculas, ou vazio se for caminho local ou formato incomum.
# O usuário (antes do @) é descartado: https://interno@externo/ vai para externo.
host_do_destino() {
  local u=$1
  case $u in
    *://*) u=${u#*://}; u=${u%%/*} ;;
    *:*) u=${u%%:*} ;;  # formato scp: usuario@host:caminho
    *) return 0 ;;
  esac
  [[ $u =~ ^[A-Za-z0-9._:@-]+$ ]] || return 0
  u=${u##*@}
  u=${u%%:*}
  printf '%s\n' "${u,,}"
}

host=$(host_do_destino "$url")
if [ -n "$host" ] && [ -r "$LISTAS/destinos" ] &&
    grep -qxF -- "$host" <<<"$(entradas "$LISTAS/destinos")"; then
  exit 0
fi

if ! TERMOS=$(entradas "$LISTAS/termos" 2>/dev/null); then
  erro "não foi possível ler a lista de termos internos; push para destino externo bloqueado."
  exit 1
fi
if [ -z "$TERMOS" ]; then
  aviso "a lista de termos internos está vazia; nada foi verificado."
  exit 0
fi
export TERMOS

falhou() { erro "não foi possível verificar $1; push bloqueado."; exit 1; }

# Lê no stdin "local<TAB>linha<TAB>texto" e imprime um achado por linha que
# contém algum termo. O texto pode ter tabulações. Os termos vêm pelo ambiente
# porque o awk -v interpretaria as barras invertidas.
varrer_termos() {
  LC_ALL=C awk '
    BEGIN { n = split(ENVIRON["TERMOS"], termo, "\n") }
    {
      texto = $0
      sub(/^[^\t]*\t[^\t]*\t/, "", texto)
      split($0, campo, "\t")
      texto = tolower(texto)
      for (i = 1; i <= n; i++)
        if (match(texto, termo[i])) {
          print campo[1] "\t" campo[2] "\ttermo interno (" substr(texto, RSTART, RLENGTH) ")"
          next
        }
    }'
}

# ─── Refs e commits a varrer ─────────────────────────────────────────

nulo() { [[ $1 =~ ^0+$ ]]; }

encontrados=""
commits=""
while read -r _ sha_local ref_remota sha_remoto; do
  nulo "$sha_local" && continue  # apagar a ref no remoto: nada a enviar

  achado=$(printf '%s\tnome\t%s\n' "$ref_remota" "$ref_remota" | varrer_termos) ||
    falhou "o nome da ref"
  encontrados+=$achado$'\n'

  if [ "$(git cat-file -t "$sha_local" 2>/dev/null)" = tag ]; then
    achado=$(git cat-file tag "$sha_local" |
      awk -v OFS='\t' -v onde="(tag ${ref_remota#refs/tags/})" '
        corpo { print onde, ++n, $0; next }
        /^tagger / { print onde, "autor", $0 }
        /^$/ { corpo = 1 }' | varrer_termos) || falhou "a tag $ref_remota"
    encontrados+=$achado$'\n'
  fi

  excluir=()
  [ -n "$remoto" ] && [ "$remoto" != "$url" ] && excluir+=(--remotes="$remoto")
  if ! nulo "$sha_remoto" && git cat-file -e "$sha_remoto^{commit}" 2>/dev/null; then
    excluir+=("$sha_remoto")
  fi
  lista=$(git rev-list --reverse "$sha_local" --not "${excluir[@]}") ||
    falhou "a lista de commits a enviar"
  commits+=$lista$'\n'
done

# ─── Conteúdo de cada commit ─────────────────────────────────────────

# --remerge-diff: num merge, mostra só o que foi escrito à mão na resolução de
# conflito; o resto já é varrido nos commits de origem. Nos demais, não muda.
diff_do_commit() {
  git -c core.quotePath=false show --format= --remerge-diff --no-color \
    --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ "$@"
}

while read -r c; do
  [ -n "$c" ] || continue
  curto=${c:0:7}
  achado=$( {
      diff_do_commit -U0 "$c" | linhas_adicionadas &&
      diff_do_commit --name-only --diff-filter=d "$c" |
        awk -v OFS='\t' 'NF { print $0, "nome", $0 }' &&
      git log -1 --format=%B "$c" |
        awk -v OFS='\t' '{ print "(mensagem)", NR, $0 }' &&
      git log -1 --format='%an <%ae>%n%cn <%ce>' "$c" |
        awk -v OFS='\t' '{ print "(autor)", NR, $0 }'
    } | varrer_termos) || falhou "o commit $curto"
  [ -z "$achado" ] || encontrados+=$(printf '%s\n' "$achado" | sed "s/^/$curto /")$'\n'
done < <(printf '%s' "$commits" | awk 'NF && !visto[$0]++')

encontrados=$(printf '%s' "$encontrados" | juntar_achados)
[ -n "$encontrados" ] || exit 0

# Sem host reconhecido, não mostra a URL: ela pode conter credencial.
erro "termo interno a caminho de um destino externo (${host:-caminho local ou formato não reconhecido})"
printf '%s\n' "$encontrados" | achados
dicas \
  "o termo continua no histórico mesmo que um commit seguinte o remova: reescreva o commit indicado" \
  "se o conteúdo é interno, ele pertence a outro repositório: confira o destino com 'git remote -v'" \
  "$DICA_FALSO_POSITIVO"
exit 1
