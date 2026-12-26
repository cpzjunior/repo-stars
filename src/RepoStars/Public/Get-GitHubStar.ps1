function Get-GitHubStar {
    <#
    .SYNOPSIS
        Lists the repositories starred by a GitHub user.

    .DESCRIPTION
        Reads the public stars of a user, most recent first, without a token.
        Only api.github.com is contacted, and nothing is changed there.

        GitHub allows 60 requests per hour per IP address without a token, and
        each request returns up to 100 stars. The command checks the limit
        first and stops with an error, returning nothing, when the list does
        not fit in what is left. Five requests are always kept in reserve.

        Store the result in a variable to filter or export it more than once
        without new requests.

    .PARAMETER User
        GitHub user name. Defaults to $env:REPOSTARS_USER.

    .PARAMETER FromDate
        Only repositories starred on or after this date (local time). The
        search ends at the first older star, which saves requests.

    .PARAMETER Archived
        Only archived repositories.

    .PARAMETER InactiveSince
        Only repositories without a push since this date (local time).

    .PARAMETER StartPage
        Page to start from (100 stars each). With this parameter, a list that
        does not fit in the hourly limit is read in parts: the command returns
        what it could read and warns which page to continue from, and when.

        If stars are added or removed between the parts, some may be repeated
        or skipped. Start one page earlier and remove the duplicates.

    .EXAMPLE
        $stars = Get-GitHubStar cpzjunior

        Stores every star, to be used several times.

    .EXAMPLE
        ghs

        Same as Get-GitHubStar, for the user in $env:REPOSTARS_USER.

    .EXAMPLE
        Get-GitHubStar cpzjunior -FromDate 2026-12-01

        Repositories starred since December 1, 2026.

    .EXAMPLE
        Get-GitHubStar cpzjunior -InactiveSince (Get-Date).AddYears(-2)

        Repositories without a push in the last two years.

    .EXAMPLE
        $stars = @(Get-GitHubStar cpzjunior -StartPage 1)
        $stars += @(Get-GitHubStar cpzjunior -StartPage 55)
        $stars = $stars | Sort-Object Url -Unique

        Reads a list of more than 5,500 stars in two parts, one hour apart.
    #>
    [CmdletBinding()]
    [Alias('ghs')]
    [OutputType('RepoStars.Star')]
    param(
        [Parameter(Position = 0)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,99}\z')]
        [string]$User,

        [Alias('f')]
        [datetime]$FromDate,

        [Alias('a')]
        [switch]$Archived,

        [Alias('i')]
        [datetime]$InactiveSince,

        [ValidateRange(1, 100000)]
        [Alias('s')]
        [int]$StartPage = 1
    )

    # With -ErrorAction SilentlyContinue, "throw" would not stop the loop below
    # and the rate limit protection would be ignored.
    $ErrorActionPreference = 'Stop'

    if (-not $PSBoundParameters.ContainsKey('User')) {
        if (-not $env:REPOSTARS_USER) { throw 'No user given. Use a GitHub user name, or set $env:REPOSTARS_USER.' }
        $User = $env:REPOSTARS_USER   # the pattern above is checked here too
    }

    $hasFromDate = $PSBoundParameters.ContainsKey('FromDate')
    $hasInactiveSince = $PSBoundParameters.ContainsKey('InactiveSince')
    $inParts = $PSBoundParameters.ContainsKey('StartPage')
    if ($hasFromDate -and $FromDate.Kind -eq 'Utc') { $FromDate = $FromDate.ToLocalTime() }
    if ($hasInactiveSince -and $InactiveSince.Kind -eq 'Utc') { $InactiveSince = $InactiveSince.ToLocalTime() }

    $activity = "Reading stars of $User"
    $stars = New-Object System.Collections.Generic.List[object]
    $rateLimit = Get-RateLimit
    $page = $StartPage
    $lastPage = $StartPage
    $continueAfter = $null

    try {
        while ($true) {
            if ($inParts -and $page -gt $StartPage -and $rateLimit.Remaining -le $script:RequestReserve) {
                $continueAfter = $rateLimit.ResetAt
                break
            }
            Assert-RequestBudget -RateLimit $rateLimit -Needed 1
            Write-Progress -Activity $activity -Status "Page $page of $lastPage" -PercentComplete ([Math]::Min(100, 100 * ($page - 1) / $lastPage))
            try {
                $response = Invoke-GitHubApi -Path "/users/$User/starred?sort=created&direction=desc&per_page=100&page=$page"
            }
            catch {
                # Blocked halfway: keep what was already read.
                if ($inParts -and $page -gt $StartPage -and $script:BlockedUntil -gt (Get-Date)) {
                    $continueAfter = $script:BlockedUntil
                    break
                }
                throw
            }

            # The header is the truth: other programs may share the same limit.
            $remaining = 0
            if ([int]::TryParse([string]$response.Headers['X-RateLimit-Remaining'], [ref]$remaining)) { $rateLimit.Remaining = $remaining }
            else { $rateLimit.Remaining-- }
            $reset = [long]0
            if ([long]::TryParse([string]$response.Headers['X-RateLimit-Reset'], [ref]$reset)) { $rateLimit.ResetAt = ConvertFrom-UnixTime -Seconds $reset }

            $reachedOlder = $false
            $items = $response.Content | ConvertFrom-Json
            foreach ($item in $items) {
                if (-not $item.repo) { continue }
                $star = ConvertTo-Star -Item $item
                if ($hasFromDate -and $star.StarredAt -lt $FromDate) {
                    $reachedOlder = $true
                    break
                }
                $stars.Add($star)
            }

            $link = [string]$response.Headers['Link']
            if ($reachedOlder -or $link -notmatch 'rel="next"') { break }
            if ($link -match '[?&]page=(\d+)[^>]*>;\s*rel="last"') { $lastPage = [int]$Matches[1] }

            # The full list has a known size: check all of it before going on.
            if (-not $hasFromDate -and -not $inParts) { Assert-RequestBudget -RateLimit $rateLimit -Needed ($lastPage - $page) -Total $lastPage }

            $page++
            if ($lastPage -lt $page) { $lastPage = $page }
            Start-Sleep -Milliseconds 250
        }
    }
    finally {
        Write-Progress -Activity $activity -Completed
    }

    if ($continueAfter) {
        Write-Warning "Read pages $StartPage to $($page - 1) of $lastPage. Continue after $($continueAfter.ToString('yyyy-MM-dd HH:mm:ss')) with -StartPage $page."
    }
    elseif ($StartPage -gt 1 -and $stars.Count -eq 0 -and -not $hasFromDate) {
        Write-Warning "There are no stars on page $StartPage."
    }

    foreach ($star in $stars) {
        if ($Archived -and -not $star.Archived) { continue }
        if ($hasInactiveSince -and -not ($star.PushedAt -and $star.PushedAt -lt $InactiveSince)) { continue }
        $star
    }
}
