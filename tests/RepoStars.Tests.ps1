# No test here reaches the network: Send-HttpGet is always replaced.

BeforeAll {
    Import-Module ([System.IO.Path]::Combine($PSScriptRoot, '..', 'src', 'RepoStars', 'RepoStars.psd1')) -Force

    function New-ApiStar {
        param($Name, $StarredAt = '2026-12-10T12:00:00Z', $PushedAt = '2026-12-01T12:00:00Z', $Archived = $false, $Description = 'A tool', $License = @{ spdx_id = 'MIT'; name = 'MIT License' })
        @{
            starred_at = $StarredAt
            repo       = @{
                full_name = $Name; html_url = "https://github.com/$Name"; description = $Description; language = 'Go'
                topics = @('cli', 'git'); license = $License; stargazers_count = 42; pushed_at = $PushedAt; archived = $Archived
            }
        }
    }

    # Simulates the API. $Pages is a list of pages, each one a list of stars.
    function Set-FakeApi {
        param([object[]]$Pages = @(), [int]$Remaining = 60, [hashtable]$Failure, [int]$FailFromPage = 1)
        $global:FakeApi = @{ Pages = $Pages; Remaining = $Remaining; Failure = $Failure; FailFromPage = $FailFromPage; Calls = New-Object System.Collections.Generic.List[string] }
        InModuleScope RepoStars { $script:BlockedUntil = [datetime]::MinValue }
        Mock -ModuleName RepoStars Start-Sleep { }
        Mock -ModuleName RepoStars Send-HttpGet {
            $api = $global:FakeApi
            $api.Calls.Add($Uri)
            $reset = [DateTimeOffset]::UtcNow.AddMinutes(30).ToUnixTimeSeconds()
            if ($Uri -like '*/rate_limit') {
                return [pscustomobject]@{ StatusCode = 200; Headers = @{}; Content = "{`"resources`":{`"core`":{`"limit`":60,`"remaining`":$($api.Remaining),`"reset`":$reset}}}" }
            }
            $page = [int]([regex]::Match($Uri, '[?&]page=(\d+)').Groups[1].Value)
            if ($api.Failure -and $page -ge $api.FailFromPage) { return [pscustomobject]$api.Failure }
            $api.Remaining--
            $headers = @{ 'X-RateLimit-Remaining' = [string]$api.Remaining }
            if ($page -lt $api.Pages.Count) {
                $base = 'https://api.github.com/user/1/starred?per_page=100&page='
                $headers['Link'] = "<$base$($page + 1)>; rel=`"next`", <$base$($api.Pages.Count)>; rel=`"last`""
            }
            $items = if ($page -le $api.Pages.Count) { @($api.Pages[$page - 1]) } else { @() }
            $content = if ($items.Count) { ConvertTo-Json -InputObject $items -Depth 6 } else { '[]' }
            [pscustomobject]@{ StatusCode = 200; Headers = $headers; Content = $content }
        }
    }
}

AfterAll {
    Remove-Module RepoStars -ErrorAction SilentlyContinue
    Remove-Variable -Name FakeApi -Scope Global -ErrorAction SilentlyContinue
}

Describe 'Module' {
    It 'exports exactly the public commands' {
        (Get-Command -Module RepoStars -CommandType Function).Name | Sort-Object | Should -Be @('Export-GitHubStar', 'Get-GitHubStar')
    }

    It 'has short aliases' {
        (Get-Alias -Name ghs).ResolvedCommandName | Should -Be 'Get-GitHubStar'
        (Get-Alias -Name ghx).ResolvedCommandName | Should -Be 'Export-GitHubStar'
        foreach ($command in 'Get-GitHubStar', 'Export-GitHubStar') {
            $parameters = (Get-Command $command).Parameters
            $parameters['FromDate'].Aliases | Should -Contain 'f'
            $parameters['Archived'].Aliases | Should -Contain 'a'
            $parameters['InactiveSince'].Aliases | Should -Contain 'i'
            $parameters['StartPage'].Aliases | Should -Contain 's'
        }
    }

    It 'has a valid manifest' {
        (Test-ModuleManifest -Path ([System.IO.Path]::Combine($PSScriptRoot, '..', 'src', 'RepoStars', 'RepoStars.psd1'))).Name | Should -Be 'RepoStars'
    }
}

Describe 'Get-GitHubStar' {
    It 'returns every field' {
        Set-FakeApi -Pages @(, @(New-ApiStar 'a/one'))
        $star = Get-GitHubStar someone
        $star.Name | Should -Be 'a/one'
        $star.Url | Should -Be 'https://github.com/a/one'
        $star.Topics | Should -Be @('cli', 'git')
        $star.License | Should -Be 'MIT'
        $star.Stars | Should -Be 42
        $star.Archived | Should -BeFalse
        $star.StarredAt.ToUniversalTime().ToString('yyyy-MM-dd HH:mm') | Should -Be '2026-12-10 12:00'
    }

    It 'reads all pages, in order' {
        Set-FakeApi -Pages @(@(New-ApiStar 'a/1'), @(New-ApiStar 'a/2'), @(New-ApiStar 'a/3'))
        (Get-GitHubStar someone).Name | Should -Be @('a/1', 'a/2', 'a/3')
        $global:FakeApi.Calls.Count | Should -Be 4
    }

    It 'accepts missing license, description, language and topics' {
        $item = New-ApiStar 'a/bare' -License $null -Description $null
        $item.repo.topics = @()
        $item.repo.language = $null
        Set-FakeApi -Pages @(, @($item))
        $star = Get-GitHubStar someone
        $star.License | Should -BeNullOrEmpty
        $star.Topics.Count | Should -Be 0
    }

    It 'returns nothing for a user without stars' {
        Set-FakeApi
        @(Get-GitHubStar someone).Count | Should -Be 0
    }

    It 'stops at the first star older than -FromDate' {
        Set-FakeApi -Pages @(
            @((New-ApiStar 'a/new'), (New-ApiStar 'a/old' -StarredAt '2026-01-10T12:00:00Z')),
            @(New-ApiStar 'a/older' -StarredAt '2025-01-10T12:00:00Z'))
        (Get-GitHubStar someone -FromDate 2026-12-01).Name | Should -Be 'a/new'
        $global:FakeApi.Calls.Count | Should -Be 2
    }

    It 'filters archived and inactive repositories' {
        Set-FakeApi -Pages @(, @(
                (New-ApiStar 'a/live'),
                (New-ApiStar 'a/archived' -Archived $true),
                (New-ApiStar 'a/stale' -PushedAt '2020-01-01T12:00:00Z')))
        (Get-GitHubStar someone -Archived).Name | Should -Be 'a/archived'
        (Get-GitHubStar someone -InactiveSince 2024-12-01).Name | Should -Be 'a/stale'
    }

    It 'refuses a user name that could change the address' {
        Set-FakeApi
        foreach ($name in 'a/b', '../x', 'a?b', "a`n", '') { { Get-GitHubStar $name } | Should -Throw }
        $global:FakeApi.Calls.Count | Should -Be 0
    }

    It 'reports an unknown user' {
        Set-FakeApi -Failure @{ StatusCode = 404; Headers = @{}; Content = '{}' }
        { Get-GitHubStar nobody } | Should -Throw '*not found*'
    }
}

Describe 'Default user' {
    BeforeAll { $savedUser = $env:REPOSTARS_USER }
    BeforeEach {
        $env:REPOSTARS_USER = 'me'
        Set-FakeApi -Pages @(, @(New-ApiStar 'a/one'))
    }
    AfterAll { $env:REPOSTARS_USER = $savedUser }

    It 'is used when no name is given' {
        (ghs).Name | Should -Be 'a/one'
        $global:FakeApi.Calls[1] | Should -BeLike '*/users/me/starred*'
        $file = ghx (Join-Path $TestDrive 'default.txt')
        [System.IO.File]::ReadAllLines($file.FullName) | Should -Be 'https://github.com/a/one'
    }

    It 'gives way to a name' {
        $null = ghs someone
        $global:FakeApi.Calls[1] | Should -BeLike '*/users/someone/starred*'
        $null = ghx someone (Join-Path $TestDrive 'named.txt')
        $global:FakeApi.Calls[3] | Should -BeLike '*/users/someone/starred*'
    }

    It 'fails without a request when it is missing or invalid' {
        $env:REPOSTARS_USER = $null
        { ghs } | Should -Throw '*REPOSTARS_USER*'
        $env:REPOSTARS_USER = '../x'
        { ghs } | Should -Throw
        $global:FakeApi.Calls.Count | Should -Be 0
    }

    It 'is not used for an empty pipeline' {
        $path = Join-Path $TestDrive 'empty.txt'
        @() | Export-GitHubStar -Path $path -WarningAction SilentlyContinue
        Test-Path -LiteralPath $path | Should -BeFalse
        $global:FakeApi.Calls.Count | Should -Be 0
    }
}

Describe 'Rate limit protection' {
    It 'sends no star request when only the reserve is left' {
        Set-FakeApi -Pages @(, @(New-ApiStar 'a/1')) -Remaining 5
        { Get-GitHubStar someone } | Should -Throw '*Stopped to avoid a GitHub block*'
        $global:FakeApi.Calls.Count | Should -Be 1
    }

    It 'stops after the first page when the whole list does not fit' {
        Set-FakeApi -Pages @(1..10 | ForEach-Object { , @(New-ApiStar "a/$_") }) -Remaining 10
        { Get-GitHubStar someone } | Should -Throw '*9 more request(s) needed, 4 available*resets at*'
        $global:FakeApi.Calls.Count | Should -Be 2
    }

    It 'suggests -FromDate when the list never fits in one hour' {
        Set-FakeApi -Pages @(1..56 | ForEach-Object { , @(New-ApiStar "a/$_") })
        { Get-GitHubStar someone } | Should -Throw '*-StartPage 1*-FromDate*'
        $global:FakeApi.Calls.Count | Should -Be 2
    }

    It 'reads the largest list that fits in one hour' {
        Set-FakeApi -Pages @(1..55 | ForEach-Object { , @(New-ApiStar "a/$_") })
        @(Get-GitHubStar someone).Count | Should -Be 55
        $global:FakeApi.Remaining | Should -Be 5
    }

    It 'keeps the reserve while reading with -FromDate' {
        Set-FakeApi -Pages @(1..20 | ForEach-Object { , @(New-ApiStar "a/$_") }) -Remaining 8
        { Get-GitHubStar someone -FromDate 2020-01-01 } | Should -Throw '*Stopped*'
        $global:FakeApi.Remaining | Should -Be 5
    }

    It 'cannot be bypassed with -ErrorAction SilentlyContinue' {
        Set-FakeApi -Pages @(1..10 | ForEach-Object { , @(New-ApiStar "a/$_") }) -Remaining 10
        try { $null = Get-GitHubStar someone -ErrorAction SilentlyContinue } catch { $null = $_ }
        $global:FakeApi.Calls.Count | Should -Be 2
    }

    It 'sends nothing until the time given by Retry-After' {
        Set-FakeApi -Failure @{ StatusCode = 403; Headers = @{ 'Retry-After' = '120' }; Content = 'secondary rate limit' }
        { Get-GitHubStar someone } | Should -Throw '*rate limit reached*'
        $calls = $global:FakeApi.Calls.Count
        { Get-GitHubStar someone } | Should -Throw '*No request was sent*'
        $global:FakeApi.Calls.Count | Should -Be $calls
        InModuleScope RepoStars { ($script:BlockedUntil - (Get-Date)).TotalSeconds | Should -BeGreaterThan 100 }
    }

    It 'waits at least one minute when GitHub gives no time' {
        Set-FakeApi -Failure @{ StatusCode = 429; Headers = @{}; Content = '' }
        { Get-GitHubStar someone } | Should -Throw '*rate limit reached*'
        InModuleScope RepoStars { ($script:BlockedUntil - (Get-Date)).TotalSeconds | Should -BeGreaterThan 50 }
    }

    It 'does not treat other refusals as a rate limit' {
        Set-FakeApi -Failure @{ StatusCode = 403; Headers = @{}; Content = 'forbidden' }
        { Get-GitHubStar someone } | Should -Throw '*HTTP 403*'
        InModuleScope RepoStars { $script:BlockedUntil | Should -Be ([datetime]::MinValue) }
    }
}

Describe 'Reading in parts' {
    It 'returns what fits and says where to continue' {
        Set-FakeApi -Pages @(1..60 | ForEach-Object { , @(New-ApiStar "a/$_") })
        $part = @(Get-GitHubStar someone -StartPage 1 -WarningVariable warning -WarningAction SilentlyContinue)
        $part.Count | Should -Be 55
        "$warning" | Should -BeLike 'Read pages 1 to 55 of 60. Continue after * with -StartPage 56.'
        $global:FakeApi.Remaining | Should -Be 5

        $global:FakeApi.Remaining = 60
        $rest = @(Get-GitHubStar someone -StartPage 56 -WarningVariable warning -WarningAction SilentlyContinue)
        $rest.Name | Should -Be @('a/56', 'a/57', 'a/58', 'a/59', 'a/60')
        $warning | Should -BeNullOrEmpty
    }

    It 'does not warn when the list ends exactly at the limit' {
        Set-FakeApi -Pages @(1..55 | ForEach-Object { , @(New-ApiStar "a/$_") })
        @(Get-GitHubStar someone -StartPage 1 -WarningVariable warning).Count | Should -Be 55
        $warning | Should -BeNullOrEmpty
    }

    It 'keeps what was read when GitHub blocks halfway' {
        Set-FakeApi -Pages @(1..5 | ForEach-Object { , @(New-ApiStar "a/$_") }) -FailFromPage 3 -Failure @{ StatusCode = 403; Headers = @{ 'Retry-After' = '120' }; Content = '' }
        $part = @(Get-GitHubStar someone -StartPage 1 -WarningVariable warning -WarningAction SilentlyContinue)
        $part.Name | Should -Be @('a/1', 'a/2')
        "$warning" | Should -BeLike '*with -StartPage 3.'
    }

    It 'still fails on other errors, and when nothing can be read' {
        Set-FakeApi -Pages @(1..5 | ForEach-Object { , @(New-ApiStar "a/$_") }) -FailFromPage 3 -Failure @{ StatusCode = 500; Headers = @{}; Content = '' }
        { Get-GitHubStar someone -StartPage 1 } | Should -Throw '*HTTP 500*'
        Set-FakeApi -Pages @(, @(New-ApiStar 'a/1')) -Remaining 5
        { Get-GitHubStar someone -StartPage 1 } | Should -Throw '*Stopped*'
    }

    It 'warns about a page past the end' {
        Set-FakeApi -Pages @(, @(New-ApiStar 'a/1'))
        @(Get-GitHubStar someone -StartPage 9 -WarningVariable warning -WarningAction SilentlyContinue).Count | Should -Be 0
        "$warning" | Should -Be 'There are no stars on page 9.'
    }

    It 'works from Export-GitHubStar' {
        Set-FakeApi -Pages @(@(New-ApiStar 'a/1'), @(New-ApiStar 'a/2'))
        $file = Export-GitHubStar someone -StartPage 2 -Path (Join-Path $TestDrive 'part.txt')
        [System.IO.File]::ReadAllLines($file.FullName) | Should -Be 'https://github.com/a/2'
    }
}

Describe 'Export-GitHubStar' {
    BeforeEach {
        Set-FakeApi -Pages @(, @(
                (New-ApiStar 'a/one' -Description "Fast, `"small`"`n[tool] caf$([char]0xE9)"),
                (New-ApiStar 'a/two' -Archived $true -Description '=HYPERLINK("x")')))
        $folder = Join-Path $TestDrive ([guid]::NewGuid())
        $null = New-Item -ItemType Directory -Path $folder
    }

    It 'writes a CSV that can be read back' {
        $file = Export-GitHubStar someone -Path (Join-Path $folder 's.csv')
        [System.IO.File]::ReadAllBytes($file.FullName)[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        $rows = @(Import-Csv -LiteralPath $file.FullName)
        $rows.Count | Should -Be 2
        $rows[0].Description | Should -Be "Fast, `"small`" [tool] caf$([char]0xE9)"
        $rows[0].Topics | Should -Be 'cli; git'
        $rows[0].StarredAt | Should -Be '2026-12-10T12:00:00Z'
        $rows[1].Description | Should -Be "'=HYPERLINK(`"x`")"
    }

    It 'writes Markdown with escaped descriptions' {
        $file = Export-GitHubStar someone -Path (Join-Path $folder 's.md')
        $lines = [System.IO.File]::ReadAllLines($file.FullName)
        $lines[2] | Should -Be "- [a/one](https://github.com/a/one) - Fast, `"small`" \[tool\] caf$([char]0xE9)"
        $lines[3] | Should -BeLike '*`*(archived)`*'
    }

    It 'writes one URL per line, without a byte order mark' {
        $file = Export-GitHubStar someone -Path (Join-Path $folder 's.TXT')
        [System.IO.File]::ReadAllBytes($file.FullName)[0] | Should -Be ([byte][char]'h')
        [System.IO.File]::ReadAllLines($file.FullName) | Should -Be @('https://github.com/a/one', 'https://github.com/a/two')
    }

    It 'takes only the file name when the stars come from the pipeline' {
        $stars = Get-GitHubStar someone
        $calls = $global:FakeApi.Calls.Count
        $file = $stars | ghx (Join-Path $folder 's.txt')
        [System.IO.File]::ReadAllLines($file.FullName).Count | Should -Be 2
        { $stars | ghx someone (Join-Path $folder 't.txt') } | Should -Throw '*not both*'
        $global:FakeApi.Calls.Count | Should -Be $calls
    }

    It 'fails without asking when there is no file' {
        { ghx someone } | Should -Throw '*No file given*'
        $global:FakeApi.Calls.Count | Should -Be 0
    }

    It 'exports several formats from one search' {
        $stars = Get-GitHubStar someone
        $calls = $global:FakeApi.Calls.Count
        $null = $stars | Export-GitHubStar -Path (Join-Path $folder 's.csv')
        $null = $stars | Export-GitHubStar -Path (Join-Path $folder 's.txt')
        $global:FakeApi.Calls.Count | Should -Be $calls
    }

    It 'passes the filters on' {
        $file = Export-GitHubStar someone -Archived -Path (Join-Path $folder 's.txt')
        [System.IO.File]::ReadAllLines($file.FullName) | Should -Be 'https://github.com/a/two'
    }

    It 'keeps an existing file unless -Force is used' {
        $path = Join-Path $folder 's.txt'
        Set-Content -LiteralPath $path -Value 'mine'
        { Export-GitHubStar someone -Path $path } | Should -Throw '*already exists*'
        Get-Content -LiteralPath $path | Should -Be 'mine'
        $global:FakeApi.Calls.Count | Should -Be 0
        $null = Export-GitHubStar someone -Path $path -Force
        @(Get-Content -LiteralPath $path).Count | Should -Be 2
    }

    It 'refuses other formats and missing folders before any request' {
        { Export-GitHubStar someone -Path (Join-Path $folder 's.xlsx') } | Should -Throw '*Unsupported*'
        { Export-GitHubStar someone -Path ([System.IO.Path]::Combine($folder, 'none', 's.csv')) } | Should -Throw '*Folder not found*'
        $global:FakeApi.Calls.Count | Should -Be 0
    }

    It 'creates nothing with -WhatIf or without stars' {
        $path = Join-Path $folder 's.txt'
        Export-GitHubStar someone -Path $path -WhatIf
        $global:FakeApi.Calls.Count | Should -Be 0
        Set-FakeApi
        Export-GitHubStar someone -Path $path -WarningAction SilentlyContinue
        Test-Path -LiteralPath $path | Should -BeFalse
    }
}
