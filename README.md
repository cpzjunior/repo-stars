| 🇺🇸 [en](README.md) | 🇧🇷 [pt-BR](README.pt-BR.md) |
|---|---|

# Repo Stars

A PowerShell module to list, filter, and export GitHub stars to CSV, Markdown, or plain URLs. It also finds archived and inactive repositories among them.

No token and no dependencies. Runs on Windows PowerShell 5.1 and PowerShell 7 on Windows, Linux, and macOS.

> [!IMPORTANT]
> Without a token, GitHub allows **60 requests per hour per IP address**, shared by every program on your network that uses the API without signing in. The module stops before using them all. See [Request Limit](#request-limit).

## Installation

Download `RepoStars-v<version>.zip` from the [releases](https://github.com/cpzjunior/repo-stars/releases) and extract it to your user modules folder. The module then loads by itself when a command is used:

```powershell
$zip = "$HOME\Downloads\RepoStars-v1.1.0.zip"
Unblock-File $zip   # Windows only: removes the downloaded-from-the-internet mark
$modules = ($env:PSModulePath -split [System.IO.Path]::PathSeparator)[0]
Expand-Archive $zip -DestinationPath $modules
```

To update, remove the `RepoStars` folder from there first. Windows PowerShell 5.1 and PowerShell 7 use different folders, so repeat the installation for each one you use.

Or run it from source, importing it in every session:

```powershell
git clone https://github.com/cpzjunior/repo-stars.git
Import-Module ./repo-stars/src/RepoStars
```

On Windows, if the execution policy prevents it from loading:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

## Usage

| Command | What it does |
|---|---|
| `ghs cpzjunior` | Lists the stars of a user (`Get-GitHubStar`) |
| `ghx cpzjunior stars.csv` | Saves them to a file (`Export-GitHubStar`) |
| `ghs` | Lists **your** stars |
| `ghx stars.csv` | Saves **your** stars |

The last two need your user name, set once in your PowerShell profile (`$PROFILE`):

```powershell
$env:REPOSTARS_USER = 'cpzjunior'
```

The filters also have one-letter aliases: `-f` (`-FromDate`), `-a` (`-Archived`), `-i` (`-InactiveSince`), and `-s` (`-StartPage`).

Read the stars once, store them in a variable, and use them as many times as you want. Only the first line sends requests:

```powershell
$stars = ghs cpzjunior

$stars | ghx stars.csv
$stars | ghx stars.md
$stars | ghx stars.txt
$stars | Where-Object Language -eq 'Go'
$stars | Where-Object Topics -contains 'cli'
```

### `Get-GitHubStar`

Lists the public stars of a user, most recent first.

| Parameter | Description |
|---|---|
| `-User` | GitHub user name. Defaults to `REPOSTARS_USER`. |
| `-FromDate` | Only repositories starred on or after this date. Ends the search early, so it uses fewer requests. |
| `-Archived` | Only archived repositories. |
| `-InactiveSince` | Only repositories without a push since this date. |
| `-StartPage` | Page to start from, to read a very long list in parts. See [More Than 5,500 Stars](#more-than-5500-stars). |

Filters can be combined. Each object contains `Name`, `Url`, `Description`, `Language`, `Topics`, `License`, `Stars`, `StarredAt`, `PushedAt`, and `Archived`. Dates are in local time.

```powershell
ghs cpzjunior -f 2026-12-01
ghs cpzjunior -a
ghs cpzjunior -i (Get-Date).AddYears(-2)
ghs cpzjunior | ConvertTo-Json
```

### `Export-GitHubStar`

Saves the stars to a file. The extension defines the format:

| Extension | Content |
|---|---|
| `.csv` | All fields, separated by commas, with dates in UTC. |
| `.md` | List of links with descriptions. |
| `.txt` | One URL per line. |

Receives the output of `Get-GitHubStar`, or a user name and the same filters:

```powershell
ghx cpzjunior recent.md -f 2026-12-01
```

An existing file is only replaced with `-Force`. In the CSV, descriptions that a spreadsheet could run as a formula start with an apostrophe.

## Example: Finding Stars Missing from Your Own List

If you keep a curated list of links, such as bookmarks or an "awesome" list in Markdown, you can find out which starred repositories are not in it yet:

```powershell
# Repositories already in the list
$links = Get-ChildItem ./my-links -Recurse -Include *.md, *.txt |
    Select-String 'github\.com/([\w.-]+/[\w.-]+)' -AllMatches |
    ForEach-Object { $_.Matches } |
    ForEach-Object { $_.Groups[1].Value -replace '(\.git|\.)$' }

# Stars that are not in the list, one URL per line
$stars = ghs cpzjunior
$missing = @($stars | Where-Object Name -notin $links)
$missing | ghx missing.txt
```

The comparison ignores letter case. A repository that was renamed after being added to the list may appear as missing, because the list still has the old name.

## Request Limit

Each request returns up to 100 stars, so 1,000 stars use 10 of the 60 hourly requests. To avoid a block, the module:

- **Checks the limit first**, with a call that does not count against the hourly limit.
- **Keeps 5 requests in reserve** for other programs.
- **Stops after the first page** if the whole list does not fit in what is left, and shows when the limit resets.
- **Sends one request at a time**, with a short pause between them, and never retries.
- **Obeys GitHub when it asks to wait:** until then, the PowerShell session sends no requests.

When it stops, the command returns an error and no partial list, unless `-StartPage` is used.

### More Than 5,500 Stars

The practical maximum is **5,500 stars** (55 pages) per hour. With `-StartPage`, a larger list is read in parts: the command returns what fits in the limit and tells where to continue.

```powershell
$stars = @(ghs cpzjunior -s 1)
# WARNING: Read pages 1 to 55 of 80. Continue after 2026-12-19 19:40:00 with -StartPage 56.

# After that time, starting one page earlier:
$stars += @(ghs cpzjunior -s 55)
$stars | Sort-Object Url -Unique | ghx stars.csv
```

To close PowerShell between the parts, save each one to its own file, such as `stars-1.txt` and `stars-2.txt`.

> [!WARNING]
> GitHub numbers the pages from the most recent star, so the list can move between one part and the next:
>
> - **Stars added in the meantime** push the list forward, and some repositories are **repeated**. `Sort-Object Url -Unique` removes them, but also sorts the list by URL.
> - **Stars removed in the meantime** pull the list back, and some repositories may be **skipped**, with no warning. Starting one page earlier than indicated covers up to 100 removals.
>
> For an exact list, do not add or remove stars until the last part is read.

## Privacy and Security

- The module contacts only `api.github.com` and does not follow redirects.
- It never asks for, reads, or stores credentials, and only sees public data.
- It changes nothing on GitHub. The only file written is the one given in `-Path`.
- There is no telemetry.

The code is short and can be read in full in [`src/RepoStars`](src/RepoStars).

## Claude Code Plugin

This repository is also a [Claude Code](https://code.claude.com) plugin marketplace. The `repo-stars` plugin teaches Claude to use the module for requests such as "which of my stars are archived?" or "export my stars to Markdown", while respecting the request limit. The module must be installed as described above.

```
/plugin marketplace add cpzjunior/repo-stars
/plugin install repo-stars@repo-stars
```

The skill can also be called directly with `/repo-stars:stars`.

## Running the Tests

```powershell
./build/test.ps1
```

The script installs [Pester](https://pester.dev) and [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) for the current user if they are missing. The tests simulate the API and send no requests to GitHub.

## Contributing

Bug reports and suggestions are welcome in the issues. Pull requests must pass the tests, add no dependencies, and keep the request limit protection.

## License

[MIT](LICENSE)

This project is not affiliated with GitHub.
