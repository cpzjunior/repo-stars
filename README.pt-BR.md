| 🇺🇸 [en](README.md) | 🇧🇷 [pt-BR](README.pt-BR.md) |
|---|---|

# Repo Stars

Módulo PowerShell para listar, filtrar e exportar stars do GitHub em CSV, Markdown ou só URLs. Também encontra repositórios arquivados e inativos entre elas.

Sem token e sem dependências. Funciona no Windows PowerShell 5.1 e no PowerShell 7, em Windows, Linux e macOS.

> [!IMPORTANT]
> Sem token, o GitHub permite **60 requisições por hora por endereço IP**, compartilhadas por todos os programas da sua rede que usam a API sem login. O módulo para antes de gastar todas. Veja [Limite de requisições](#limite-de-requisições).

## Instalação

Baixe o `RepoStars-v<versão>.zip` nos [releases](https://github.com/cpzjunior/repo-stars/releases) e extraia na pasta de módulos do seu usuário. Depois disso, o módulo carrega sozinho quando um comando é usado:

```powershell
$zip = "$HOME\Downloads\RepoStars-v1.1.0.zip"
Unblock-File $zip   # só no Windows: remove a marca de arquivo baixado da internet
$modules = ($env:PSModulePath -split [System.IO.Path]::PathSeparator)[0]
Expand-Archive $zip -DestinationPath $modules
```

Para atualizar, remova antes a pasta `RepoStars` de lá. O Windows PowerShell 5.1 e o PowerShell 7 usam pastas diferentes, então repita a instalação em cada um que você usa.

Ou use direto do código-fonte, importando em cada sessão:

```powershell
git clone https://github.com/cpzjunior/repo-stars.git
Import-Module ./repo-stars/src/RepoStars
```

No Windows, se a política de execução impedir o carregamento:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

## Uso

| Comando | O que faz |
|---|---|
| `ghs cpzjunior` | Lista as stars de um usuário (`Get-GitHubStar`) |
| `ghx cpzjunior stars.csv` | Salva em um arquivo (`Export-GitHubStar`) |
| `ghs` | Lista as **suas** stars |
| `ghx stars.csv` | Salva as **suas** stars |

Os dois últimos precisam do seu nome de usuário, definido uma vez no perfil do PowerShell (`$PROFILE`):

```powershell
$env:REPOSTARS_USER = 'cpzjunior'
```

Os filtros também têm atalhos de uma letra: `-f` (`-FromDate`), `-a` (`-Archived`), `-i` (`-InactiveSince`) e `-s` (`-StartPage`).

Leia as stars uma vez, guarde em uma variável e use quantas vezes quiser. Só a primeira linha faz requisições:

```powershell
$stars = ghs cpzjunior

$stars | ghx stars.csv
$stars | ghx stars.md
$stars | ghx stars.txt
$stars | Where-Object Language -eq 'Go'
$stars | Where-Object Topics -contains 'cli'
```

### `Get-GitHubStar`

Lista as stars públicas de um usuário, das mais recentes para as mais antigas.

| Parâmetro | Descrição |
|---|---|
| `-User` | Nome do usuário no GitHub. O padrão é `REPOSTARS_USER`. |
| `-FromDate` | Só repositórios estrelados a partir desta data. A busca termina antes e gasta menos requisições. |
| `-Archived` | Só repositórios arquivados. |
| `-InactiveSince` | Só repositórios sem push desde esta data. |
| `-StartPage` | Página inicial, para ler uma lista muito longa em partes. Veja [Mais de 5.500 stars](#mais-de-5500-stars). |

Os filtros podem ser combinados. Cada objeto contém `Name`, `Url`, `Description`, `Language`, `Topics`, `License`, `Stars`, `StarredAt`, `PushedAt` e `Archived`. As datas estão no horário local.

```powershell
ghs cpzjunior -f 2026-12-01
ghs cpzjunior -a
ghs cpzjunior -i (Get-Date).AddYears(-2)
ghs cpzjunior | ConvertTo-Json
```

### `Export-GitHubStar`

Salva as stars em um arquivo. A extensão define o formato:

| Extensão | Conteúdo |
|---|---|
| `.csv` | Todos os campos, separados por vírgula, com datas em UTC. |
| `.md` | Lista de links com descrições. |
| `.txt` | Uma URL por linha. |

Recebe a saída de `Get-GitHubStar`, ou um nome de usuário e os mesmos filtros:

```powershell
ghx cpzjunior recentes.md -f 2026-12-01
```

Um arquivo existente só é substituído com `-Force`. No CSV, descrições que uma planilha poderia executar como fórmula começam com apóstrofo.

## Exemplo: encontrar stars que faltam na sua lista

Se você mantém uma lista de links, como favoritos ou uma lista "awesome" em Markdown, dá para descobrir quais repositórios estrelados ainda não estão nela:

```powershell
# Repositórios que já estão na lista
$links = Get-ChildItem ./my-links -Recurse -Include *.md, *.txt |
    Select-String 'github\.com/([\w.-]+/[\w.-]+)' -AllMatches |
    ForEach-Object { $_.Matches } |
    ForEach-Object { $_.Groups[1].Value -replace '(\.git|\.)$' }

# Stars que não estão na lista, uma URL por linha
$stars = ghs cpzjunior
$missing = @($stars | Where-Object Name -notin $links)
$missing | ghx missing.txt
```

A comparação ignora maiúsculas e minúsculas. Um repositório renomeado depois de entrar na lista pode aparecer como faltante, porque a lista ainda tem o nome antigo.

## Limite de requisições

Cada requisição traz até 100 stars. Assim, 1.000 stars gastam 10 das 60 requisições por hora. Para evitar um bloqueio, o módulo:

- **Consulta o limite antes**, com uma chamada que não conta no limite por hora.
- **Guarda 5 requisições de reserva** para outros programas.
- **Para depois da primeira página** se a lista inteira não couber no que resta, e mostra quando o limite será renovado.
- **Faz uma requisição por vez**, com uma pequena pausa entre elas, e nunca tenta de novo.
- **Obedece quando o GitHub pede para esperar:** até lá, a sessão do PowerShell não faz requisições.

Quando para, o comando devolve um erro, e nunca uma lista parcial, a menos que `-StartPage` seja usado.

### Mais de 5.500 stars

O máximo prático é de **5.500 stars** (55 páginas) por hora. Com `-StartPage`, uma lista maior é lida em partes: o comando devolve o que couber no limite e informa onde continuar.

```powershell
$stars = @(ghs cpzjunior -s 1)
# WARNING: Read pages 1 to 55 of 80. Continue after 2026-12-19 19:40:00 with -StartPage 56.

# Depois desse horário, começando uma página antes:
$stars += @(ghs cpzjunior -s 55)
$stars | Sort-Object Url -Unique | ghx stars.csv
```

Para fechar o PowerShell entre as partes, salve cada uma em um arquivo, como `stars-1.txt` e `stars-2.txt`.

> [!WARNING]
> O GitHub numera as páginas a partir da star mais recente. Por isso, a lista pode se mover entre uma parte e outra:
>
> - **Stars adicionadas nesse intervalo** empurram a lista, e alguns repositórios aparecem **repetidos**. O `Sort-Object Url -Unique` remove as repetições, mas também ordena a lista por URL.
> - **Stars removidas nesse intervalo** puxam a lista, e alguns repositórios podem ser **pulados**, sem aviso. Começar uma página antes da indicada cobre até 100 remoções.
>
> Para uma lista exata, não adicione nem remova stars até ler a última parte.

## Privacidade e segurança

- O módulo acessa só `api.github.com` e não segue redirecionamentos.
- Nunca pede, lê ou guarda credenciais, e só vê dados públicos.
- Não altera nada no GitHub. O único arquivo gravado é o informado em `-Path`.
- Não há telemetria.

O código é curto e pode ser lido por inteiro em [`src/RepoStars`](src/RepoStars).

## Plugin para o Claude Code

Este repositório também é um marketplace de plugins do [Claude Code](https://code.claude.com). O plugin `repo-stars` ensina o Claude a usar o módulo em pedidos como "quais das minhas stars foram arquivadas?" ou "exporta minhas stars em Markdown", respeitando o limite de requisições. O módulo precisa estar instalado, como descrito acima.

```
/plugin marketplace add cpzjunior/repo-stars
/plugin install repo-stars@repo-stars
```

A skill também pode ser chamada direto com `/repo-stars:stars`.

## Testes

```powershell
./build/test.ps1
```

O script instala o [Pester](https://pester.dev) e o [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) para o usuário atual, se não existirem. Os testes simulam a API e não fazem requisições ao GitHub.

## Contribuição

Relatos de erros e sugestões são bem-vindos nas issues. Pull requests precisam passar nos testes, não incluir dependências e manter a proteção do limite de requisições.

## Licença

[MIT](LICENSE)

Este projeto não é afiliado ao GitHub.
