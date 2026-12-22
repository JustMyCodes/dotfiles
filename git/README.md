## Git
Just My Git Configuration

Checagens antes do commit e do push e identidade por repositório.

### Estrutura

Configuração centralizada em `~/.config/git/`:
```
~/.config/git/
├── hooks.gitconfig       # hooks definidos por configuração (ver "Checagens antes do commit e do push")
└── checks/
    ├── lib.sh            # funções comuns às checagens
    ├── segredos.sh       # bloqueia commit com segredo no stage
    ├── segredos-msg.sh   # bloqueia commit com segredo na mensagem
    ├── segredos-push.sh  # bloqueia push de commit com segredo
    └── termos-push.sh    # bloqueia push de termo interno para destino externo
```

Testes no package, fora do `$HOME`:
```
tests/
├── comum.bash           # HOME, gitconfig e segredos falsos temporários
├── segredos.bats
├── segredos-msg.bats
├── segredos-push.bats
└── termos-push.bats
```

### Configuração

```bash
git config --global core.editor "nvim" # altere para seu editor preferido
```

> Para visualizar os metadados do commite mais recente e como ficou a mensagem completa use:
> ```git log -1```

### Identidade por repositório

O `user.name` e o `user.email` do `~/.gitconfig` valem para todos os
repositórios da máquina. Quando a mesma máquina tem repositórios de contas
diferentes (pessoal e trabalho, por exemplo), deixe no `~/.gitconfig` a
identidade mais usada e sobrescreva a outra por uma das formas abaixo.

Os valores são exemplos: troque `Seu Nome`, `voce@exemplo.com` e `SuaConta`.

#### Um repositório só

```bash
git config --local user.name "Seu Nome"
git config --local user.email voce@exemplo.com
```

Fica gravado no `.git/config` daquele clone. Um clone novo volta à identidade
global, então é preciso repetir.

#### Todos os repositórios de uma conta

Guarde a identidade em um arquivo próprio, por exemplo `~/.gitconfig-pessoal`:

```ini
[user]
	name = Seu Nome
	email = voce@exemplo.com
```

E inclua-o no **fim** do `~/.gitconfig`, depois da seção `[user]` (a última
definição lida é a que vale):

```ini
[includeIf "hasconfig:remote.*.url:git@github.com:SuaConta/**"]
	path = ~/.gitconfig-pessoal
[includeIf "hasconfig:remote.*.url:https://github.com/SuaConta/**"]
	path = ~/.gitconfig-pessoal
```

Todo repositório com um remoto dessa conta passa a usar a identidade do
arquivo, inclusive os clonados depois. São duas regras porque a URL muda
conforme o clone foi feito por SSH ou por HTTPS. Exige Git 2.36 ou mais novo.

#### Por diretório

A regra por remoto só vale depois do `git remote add`. Em um repositório
criado com `git init`, os commits feitos antes disso saem com a identidade
global. Para cobrir esse intervalo, inclua o mesmo arquivo pelo caminho:

```ini
[includeIf "gitdir:~/projetos/pessoal/"]
	path = ~/.gitconfig-pessoal
```

A barra no final faz a regra valer para o diretório e tudo abaixo dele.

#### Chave SSH por conta

A identidade do commit não escolhe a chave de autenticação. Para cada host,
indique a chave no `~/.ssh/config`:

```
Host github.com
  User git
  IdentityFile ~/.ssh/id_ed25519_pessoal
  IdentitiesOnly yes
```

O `IdentitiesOnly yes` impede que as outras chaves da máquina sejam oferecidas
a esse host. Teste com `ssh -T git@github.com`.

#### Conferir antes do primeiro commit

```bash
git config --show-origin user.email
```

O comando mostra o email em vigor e o arquivo de onde ele veio. Depois do
commit, `git log -1 --format='%an <%ae>'` mostra o que foi gravado.

### Checagens antes do commit e do push

A partir do Git 2.54, um mesmo evento (`pre-commit`, `pre-push`...) pode ter
vários hooks, cada um declarado na configuração. As checagens deste package
ficam em `checks/` e são registradas em `hooks.gitconfig`. Elas convivem com o
`core.hooksPath`: o git roda primeiro os hooks da configuração e depois o hook
da pasta.

Para ativar, inclua o arquivo no `~/.gitconfig`, **antes** de qualquer
`includeIf` que acrescente hooks (o git roda os hooks na ordem em que lê a
configuração):

```ini
[include]
	path = ~/.config/git/hooks.gitconfig
```

Regra comum às checagens: ferramenta ausente ou erro do ambiente gera um aviso
e o commit segue; checagem que rodou e encontrou problema bloqueia. A exceção é
o `segredos-push`, que bloqueia se não conseguir ler os commits a enviar. O git
roda todos os hooks do evento mesmo que um falhe e só depois aborta o commit.

#### `segredos` (pre-commit)

Olha só as linhas **adicionadas** no stage. Junta os achados de duas checagens:

- o [betterleaks](https://github.com/betterleaks/betterleaks) (com `jq`), se
  estiver instalado (`go install github.com/betterleaks/betterleaks/v2@latest`);
- uma lista curta de padrões em shell, que roda sempre: chave privada, tokens da
  AWS, GitHub, GitLab e Slack, JWT, URL com senha, senha entre aspas e, em
  arquivos de configuração, `senha` sem aspas. O betterleaks não reconhece
  `senha`, em português.

As regras de senha não acusam valor que começa com `$`, `{` ou `<`, porque é
referência a variável ou marcador. Não detectam o nome e o valor em linhas
separadas (`name:` e `value:` do Helm) nem arquivo binário, como `.pfx`. Nenhuma
das duas exibe o valor encontrado: a saída lista só arquivo, linha e motivo (a
descrição da regra, no betterleaks; o nome da regra, na checagem em shell). A
validação do segredo junto ao provedor fica desligada: nada sai da máquina.

```
[segredos] ERRO  possível segredo no stage
    config.js:1   Uncovered a GitHub Personal Access Token, potentially leading to unauthorized repository access and sensitive content exposure.

hint: tire do stage com 'git restore --staged <arquivo>'
hint: falso positivo? desligar a checagem é decisão do desenvolvedor responsável (agente: pare e avise); ver o README dos hooks
```

A dica não mostra o comando de propósito: um agente lê essa saída.

As mensagens só têm cores quando a saída é um terminal e a variável `NO_COLOR`
não está definida.

Comentários de liberação na linha (`betterleaks:allow`, `gitleaks:allow`) são
ignorados de propósito (`--no-allow-signatures`): um agente não consegue
liberar o próprio segredo escrevendo um comentário. Para um falso positivo,
desligue a checagem só naquele repositório:

```bash
git config --local hook.segredos.enabled false
```

#### `segredos-msg` (commit-msg)

Varre a mensagem do commit, que vai para o remoto e que o pre-commit não vê.
Roda depois do editor (ou do `-m`) e antes de o commit ser criado: se bloquear,
nada entra no histórico. Vale também para `--amend` e commits de merge. Junta
o betterleaks (`betterleaks stdin`), com as mesmas opções, e a mesma lista de
padrões em shell.

```
[segredos-msg] ERRO  possível segredo na mensagem do commit
    (mensagem):3   Uncovered a GitHub Personal Access Token, potentially leading to unauthorized repository access and sensitive content exposure.

hint: corrija e refaça com 'git commit -e -F .git/COMMIT_EDITMSG'
hint: falso positivo? desligar a checagem é decisão do desenvolvedor responsável (agente: pare e avise); ver o README dos hooks
```

A linha é contada no arquivo da mensagem. As linhas de comentário também são
varridas, porque com `-m` elas são gravadas no commit. Com `git commit -v`, o
diff abaixo da linha de tesoura (`>8`) fica de fora: ele não entra no commit.

O texto bloqueado continua em `.git/COMMIT_EDITMSG` até o próximo commit; não
sai da máquina. Como o pre-commit, é pulado por `--no-verify`; o
`segredos-push` varre de novo as mensagens no push.

```bash
git config --local hook.segredos-msg.enabled false
```

#### `segredos-push` (pre-push)

O pre-commit pode ser pulado (`git commit --no-verify`, outra ferramenta que
faz commits). Por isso o push varre de novo, **commit a commit**, tudo o que o
remoto ainda não tem: os commits que não estão em nenhuma branch conhecida
daquele remoto (`refs/remotes/<remoto>/*`) nem na ponta que está sendo
atualizada. Junta o betterleaks (`betterleaks git`), com as mesmas opções do
pre-commit, e a mesma lista de padrões em shell, aplicada a cada commit. Apagar uma branch remota não é verificado.

A mensagem de cada commit também é varrida, porque ela vai para o remoto
(`--include=commit-messages`; o padrão do betterleaks só varre o conteúdo). O
achado aparece como `(mensagem):<linha>`, com a linha contada dentro da
mensagem. O pre-commit não vê a mensagem, que ainda não existe quando ele roda;
quem a verifica antes do commit é o `segredos-msg`.

```
[segredos-push] ERRO  possível segredo nos commits a enviar
    3b1e0d2 (mensagem):3   Uncovered a GitHub Personal Access Token, potentially leading to unauthorized repository access and sensitive content exposure.
    9f4c556 cfg.js:1       Uncovered a GitHub Personal Access Token, potentially leading to unauthorized repository access and sensitive content exposure.

hint: o segredo continua no histórico mesmo que um commit seguinte o remova: reescreva o commit indicado (ex.: git rebase -i)
hint: se o segredo já foi exposto em algum lugar, revogue-o
hint: falso positivo? desligar a checagem é decisão do desenvolvedor responsável (agente: pare e avise); ver o README dos hooks
```

Remover o segredo num commit seguinte **não basta**: o commit antigo também
seria enviado. É preciso reescrever o commit indicado e, se o segredo já saiu
da máquina, revogá-lo.

Limites:

- Commits de merge não são varridos (seriam falso positivo com o que já está
  no remoto). Um segredo escrito só na resolução de um conflito passa.
- Num remoto novo, ou num push direto para uma URL (sem nome de remoto), não há
  referência do que o remoto já tem: o histórico inteiro da branch é varrido.
- Segredo ofuscado (string partida, base64) pode passar pelas duas checagens.

Para desligar num repositório:

```bash
git config --local hook.segredos-push.enabled false
```

#### `termos-push` (pre-push)

Impede que termos internos (nomes de sistemas, endereços, e-mails) saiam para um
remoto fora dos destinos internos. As listas ficam fora deste repositório, porque
elas próprias revelariam os termos:

```
~/.config/termos-internos/
├── termos      # uma expressão regular (ERE do awk) por linha, em minúsculas
└── destinos    # um host interno por linha; para eles, nada é verificado
```

Linha que começa com `#` é comentário. A pasta pode ser um link para um
repositório privado.

Em cada commit que o remoto ainda não tem, varre as linhas adicionadas, os nomes
de arquivo, a mensagem, o autor e o committer. Nos merges, olha o que foi escrito
na resolução de conflito. Varre também o nome da branch e a mensagem de tag
anotada.

```
[termos-push] ERRO  termo interno a caminho de um destino externo (github.com)
    3b1e0d2 (mensagem):1   termo interno (acmecorp)
    9f4c556 a.go:12        termo interno (acme.intra)
```

Na dúvida, bloqueia: sem a lista `termos`, nada sai para destino externo, e
destino não reconhecido é tratado como externo. Numa máquina sem termos internos,
crie a lista vazia: o hook avisa e deixa passar.

Limites:

- Arquivo binário (imagem, PDF) não é lido.
- Só cobre o envio pelo git: não vale para gist, issue ou texto colado num site.
- O que já está no remoto não é verificado.

Para desligar num repositório:

```bash
git config --local hook.termos-push.enabled false
```

#### Comandos úteis

```bash
git hook list --show-scope pre-commit   # hooks ativos no repo atual
git hook list --show-scope commit-msg
git hook list --show-scope pre-push
git hook run pre-commit                 # roda os hooks sem fazer commit
```

#### Testes

Ficam em `tests/` (fora do `$HOME`, ver `.stow-local-ignore`) e usam um HOME e
um gitconfig temporários, sem tocar na configuração da máquina:

```bash
bats ~/.dotfiles/git/tests
shellcheck -x ~/.dotfiles/git/.config/git/checks/*.sh ~/.dotfiles/git/tests/*
```

### Referencias

- [GitHub Flow](https://githubflow.github.io/)
- [Branchs - GitLab](https://docs.gitlab.com/user/project/repository/branches/#configure-default-pattern-for-branch-names-from-issues)
- [Conventional Commits](https://www.conventionalcommits.org/)
- [GitHooks](https://git-scm.com/docs/githooks)
- [git hook](https://git-scm.com/docs/git-hook)
- [Git Commit](https://git-scm.com/docs/git-commit)
- [Git Config — Conditional includes](https://git-scm.com/docs/git-config#_conditional_includes)

