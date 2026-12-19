function ConvertTo-LocalDate {
    <#
    .SYNOPSIS
        Converts an API date to local time. ConvertFrom-Json returns text on
        Windows PowerShell 5.1 and [datetime] on PowerShell 7.
    #>
    [CmdletBinding()]
    param([AllowNull()]$Value)

    if ($null -eq $Value -or $Value -eq '') { return }
    if ($Value -is [datetime]) { return $Value.ToLocalTime() }
    [DateTimeOffset]::Parse($Value, [cultureinfo]::InvariantCulture).LocalDateTime
}

function ConvertTo-Star {
    <#
    .SYNOPSIS
        Turns one item of the "starred" API response into a RepoStars.Star object.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Item)

    $repo = $Item.repo
    $license = $null
    if ($repo.license) {
        $license = if ($repo.license.spdx_id -and $repo.license.spdx_id -ne 'NOASSERTION') { $repo.license.spdx_id } else { $repo.license.name }
    }

    [pscustomobject]@{
        PSTypeName  = 'RepoStars.Star'
        Name        = $repo.full_name
        Url         = $repo.html_url
        Description = $repo.description
        Language    = $repo.language
        Topics      = [string[]]@($repo.topics | Where-Object { $_ })
        License     = $license
        Stars       = [int]$repo.stargazers_count
        StarredAt   = ConvertTo-LocalDate $Item.starred_at
        PushedAt    = ConvertTo-LocalDate $repo.pushed_at
        Archived    = [bool]$repo.archived
    }
}
