function ConvertTo-SingleLine {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Text)

    ($Text -replace '\s+', ' ').Trim()
}

function Format-StarCsv {
    <#
    .SYNOPSIS
        One CSV line per star, with a header. Dates are in UTC (ISO 8601).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][object[]]$Star)

    $toUtc = {
        param($Date)
        if ($Date) { ([datetime]$Date).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture) }
    }

    $rows = foreach ($s in $Star) {
        $description = ConvertTo-SingleLine $s.Description
        # Spreadsheets run cells that start with these characters as formulas,
        # and descriptions are written by strangers.
        if ($description -match '^[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]') { $description = "'" + $description }

        [pscustomobject][ordered]@{
            Name        = $s.Name
            Url         = $s.Url
            Description = $description
            Language    = $s.Language
            Topics      = $s.Topics -join '; '
            License     = $s.License
            Stars       = $s.Stars
            StarredAt   = & $toUtc $s.StarredAt
            PushedAt    = & $toUtc $s.PushedAt
            Archived    = $s.Archived
        }
    }
    $rows | ConvertTo-Csv -NoTypeInformation
}

function Format-StarMarkdown {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][object[]]$Star)

    '# GitHub Stars'
    ''
    foreach ($s in $Star) {
        $line = "- [$($s.Name)]($($s.Url))"
        $description = (ConvertTo-SingleLine $s.Description) -replace '([\\`*_\[\]<>])', '\$1'
        if ($description) { $line += " - $description" }
        if ($s.Archived) { $line += ' *(archived)*' }
        $line
    }
}
