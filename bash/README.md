# Bash Prompt

Just my Bash Configuration.

## Dependências

- `git` (fornece `/usr/lib/git-core/git-sh-prompt`)
- [Nerd Font](https://www.nerdfonts.com/) instalada e configurada no terminal

## Instalação

Aplicada via **stow** (ver README principal do repositório).

### Ajustes no `~/.bashrc`

**1. Comente** o bloco de prompt padrão do Debian — de `#force_color_prompt=yes` até `unset color_prompt force_color_prompt`, incluindo os dois `if` que definem o `PS1`:

```bash
# #force_color_prompt=yes
#
# if [ -n "$force_color_prompt" ]; then
#     ...
# fi
#
# if [ "$color_prompt" = yes ]; then
#     PS1=...
# else
#     PS1=...
# fi
# unset color_prompt force_color_prompt
```

**2. Adicione** ao final do arquivo:

```bash
# Prompt customizado
if [ -f "$HOME/.config/bash/prompt.sh" ]; then
    . "$HOME/.config/bash/prompt.sh"
fi
```

> Ajuste o caminho conforme o destino do symlink criado pelo stow.

**Opção: carregar todos os arquivos com um loop.** Em vez de um bloco por arquivo (este e o do [Node](#troca-automática-da-versão-do-node-opcional)), adicione ao `~/.bashrc`, no lugar desses blocos e **antes** do trecho do Debian que põe o título do xterm no `PS1` (`case "$TERM" in xterm*...`):

```bash
# Configurações do bash vindas dos dotfiles (prompt, nvm-auto, ia...)
for f in "$HOME"/.config/bash/*.sh; do
    [ -r "$f" ] && . "$f"
done
unset f
```

> Assim, novos arquivos em `~/.config/bash/` são carregados sem editar o `.bashrc`, inclusive os que outros repositórios colocam ali via stow (ex.: `ia.sh`). Todo `.sh` da pasta roda a cada terminal aberto, em ordem alfabética; se um arquivo depender de outro, use prefixos (`10-prompt.sh`, `20-nvm-auto.sh`).
> Remova os blocos individuais desses arquivos: com eles e o loop, o `prompt.sh` roda duas vezes e o cabeçalho aparece duplicado.

**3. Recarregue:**

```bash
source ~/.bashrc
```

## Troca automática da versão do Node (opcional)

O `nvm-auto.sh` troca a versão do Node ao entrar num diretório:

- com `.nvmrc` no diretório: `nvm use` (versão do arquivo);
- sem `.nvmrc`, mas com `package.json`, `index.js`, `index.ts` ou `node_modules/`: `nvm use default`.

Requer o [nvm](https://github.com/nvm-sh/nvm) instalado.

**1. Adicione** ao `~/.bashrc`, em qualquer ponto (dispensável se você usa a [opção do loop](#ajustes-no-bashrc)):

```bash
# Troca automática da versão do Node
if [ -f "$HOME/.config/bash/nvm-auto.sh" ]; then
    . "$HOME/.config/bash/nvm-auto.sh"
fi
```

**2. Recarregue** e teste:

```bash
source ~/.bashrc
```

```bash
cd /caminho/de/um/projeto/com/nvmrc && node -v
```

> A verificação roda via `PROMPT_COMMAND`, antes de cada prompt, e só chama o `nvm` quando o diretório muda. Por isso cobre `cd`, `pushd`, `popd` e `autocd`, e o arquivo pode ser carregado antes do `nvm.sh`: o `nvm` só é procurado no primeiro prompt, com o `.bashrc` já carregado.
> O `.nvmrc` só é procurado no diretório atual. Em subdiretórios do projeto (ex.: `src/`), vale a regra do `package.json`/`node_modules`, se houver.

## Uso como root

O root possui `.bashrc` próprio e não herda a configuração do usuário.

**1. Copie o arquivo** (cópia pertencente ao root, por segurança):

```bash
sudo mkdir -p /root/.config/bash
sudo install -o root -g root -m 644 ~/.config/bash/prompt.sh /root/.config/bash/prompt.sh
```
ou
```bash
sudo mkdir -p /root/.config/bash
sudo cp ~/dotfiles/bash/.config/bash/prompt.sh /root/.config/bash/prompt.sh
sudo chown root:root /root/.config/bash/prompt.sh
```

**2. Adicione ao final de `/root/.bashrc`:**

```bash
# Prompt customizado
if [ -f "$HOME/.config/bash/prompt.sh" ]; then
    . "$HOME/.config/bash/prompt.sh"
fi
```

**3. Teste:**

```bash
sudo -i
```

> **Nota:** ao atualizar o `prompt.sh` nos dotfiles, repita o passo 1 para sincronizar a cópia do root.

## Notas

- `Ctrl+L` foi remapeado para executar `clear` de fato (preservando o texto digitado na linha), garantindo que o cabeçalho e o prompt completo sejam redesenhados.
- A cor do prompt é forçada (`color_prompt=yes`) — em terminais sem suporte a cor (raro), as sequências de escape aparecerão como texto.
- O indicador `\$` do bash exibe `$` para usuário comum e `#` para root automaticamente.