function Send-HttpGet {
    <#
    .SYNOPSIS
        Sends one GET request and returns status, headers and body as plain values.
    .DESCRIPTION
        HttpClient behaves the same on Windows PowerShell 5.1 and PowerShell 7,
        unlike Invoke-WebRequest. Redirects are not followed, so the module
        cannot be sent to another host.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Uri)

    if (-not $script:HttpClient) {
        if ($PSVersionTable.PSEdition -ne 'Core') {
            Add-Type -AssemblyName System.Net.Http
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        }
        $handler = New-Object System.Net.Http.HttpClientHandler
        $handler.AllowAutoRedirect = $false
        $client = New-Object System.Net.Http.HttpClient -ArgumentList $handler
        $client.Timeout = [timespan]::FromSeconds(60)
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('User-Agent', 'RepoStars')
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('Accept', 'application/vnd.github.star+json')
        [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('X-GitHub-Api-Version', '2022-11-28')
        $script:HttpClient = $client
    }

    $response = $script:HttpClient.GetAsync($Uri).GetAwaiter().GetResult()
    try {
        $headers = @{}
        foreach ($header in $response.Headers) { $headers[$header.Key] = $header.Value -join ', ' }
        $bytes = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        [pscustomobject]@{
            StatusCode = [int]$response.StatusCode
            Headers    = $headers
            Content    = [System.Text.Encoding]::UTF8.GetString($bytes)
        }
    }
    finally {
        $response.Dispose()
    }
}

function ConvertFrom-UnixTime {
    [CmdletBinding()]
    [OutputType([datetime])]
    param([Parameter(Mandatory)][long]$Seconds)

    [DateTimeOffset]::FromUnixTimeSeconds($Seconds).LocalDateTime
}

function Invoke-GitHubApi {
    <#
    .SYNOPSIS
        Calls the GitHub API, refusing to do so while GitHub has asked to wait.
    .DESCRIPTION
        Never retries. Insisting after a rate limit response is what leads
        GitHub to block an address for longer.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $now = Get-Date
    if ($script:BlockedUntil -gt $now) {
        throw "GitHub asked to wait. No request was sent. Try again after $($script:BlockedUntil.ToString('yyyy-MM-dd HH:mm:ss'))."
    }

    try {
        $response = Send-HttpGet -Uri ($script:ApiRoot + $Path)
    }
    catch {
        throw "Could not reach api.github.com: $($_.Exception.GetBaseException().Message)"
    }

    if ($response.StatusCode -eq 200) { return $response }

    $headers = $response.Headers
    $isRateLimit = $response.StatusCode -eq 429 -or ($response.StatusCode -eq 403 -and (
            $headers['Retry-After'] -or $headers['X-RateLimit-Remaining'] -eq '0' -or $response.Content -match 'rate limit'))
    if ($isRateLimit) {
        $retryAfter = 0
        if ([int]::TryParse([string]$headers['Retry-After'], [ref]$retryAfter) -and $retryAfter -gt 0) {
            $until = $now.AddSeconds($retryAfter)
        }
        elseif ($headers['X-RateLimit-Remaining'] -eq '0' -and $headers['X-RateLimit-Reset']) {
            $until = ConvertFrom-UnixTime -Seconds $headers['X-RateLimit-Reset']
        }
        else {
            $until = $now
        }
        # GitHub recommends waiting at least one minute when it gives no time.
        if ($until -lt $now.AddSeconds(60)) { $until = $now.AddSeconds(60) }
        $script:BlockedUntil = $until
        throw "GitHub rate limit reached. Try again after $($until.ToString('yyyy-MM-dd HH:mm:ss')). Until then, this session sends no requests."
    }

    if ($response.StatusCode -eq 404) { throw 'GitHub user not found.' }
    throw "GitHub API returned HTTP $($response.StatusCode)."
}

function Get-RateLimit {
    <#
    .SYNOPSIS
        Reads the current limit. This call does not count against the hourly limit.
    #>
    [CmdletBinding()]
    param()

    $core = ((Invoke-GitHubApi -Path '/rate_limit').Content | ConvertFrom-Json).resources.core
    [pscustomobject]@{
        Limit     = [int]$core.limit
        Remaining = [int]$core.remaining
        ResetAt   = ConvertFrom-UnixTime -Seconds $core.reset
    }
}

function Assert-RequestBudget {
    <#
    .SYNOPSIS
        Stops before sending requests that would use up the hourly limit.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$RateLimit,
        [Parameter(Mandatory)][int]$Needed,
        # Requests of the whole search, including the ones already sent.
        [int]$Total = $Needed
    )

    $available = [Math]::Max(0, $RateLimit.Remaining - $script:RequestReserve)
    if ($Needed -le $available) { return }

    $message = "Stopped to avoid a GitHub block: $Needed more request(s) needed, $available available ($($script:RequestReserve) are kept in reserve)."
    if ($Total -gt ($RateLimit.Limit - $script:RequestReserve)) {
        $message += ' This list does not fit in the hourly limit. Use -StartPage 1 to read it in parts, or -FromDate to read only the most recent stars.'
    }
    else {
        $message += " The limit resets at $($RateLimit.ResetAt.ToString('yyyy-MM-dd HH:mm:ss'))."
    }
    throw $message
}
