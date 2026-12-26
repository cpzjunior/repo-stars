function Export-GitHubStar {
    <#
    .SYNOPSIS
        Saves the stars of a GitHub user to a CSV, Markdown, or text file.

    .DESCRIPTION
        The file extension defines the format:
          .csv  all fields, dates in UTC
          .md   list of links with descriptions
          .txt  one URL per line

        Receives a user name, or the output of Get-GitHubStar. The second form
        sends no requests, so prefer it to export more than one format.

        Returns the created file. No file is created when there are no stars.

    .PARAMETER User
        GitHub user name. Defaults to $env:REPOSTARS_USER.

    .PARAMETER InputObject
        Stars returned by Get-GitHubStar.

    .PARAMETER Path
        File to create, ending in .csv, .md, or .txt.

    .PARAMETER FromDate
        Only repositories starred on or after this date (local time).

    .PARAMETER Archived
        Only archived repositories.

    .PARAMETER InactiveSince
        Only repositories without a push since this date (local time).

    .PARAMETER StartPage
        Page to start from, to export in parts a list that does not fit in the
        hourly limit. See Get-GitHubStar.

    .PARAMETER Force
        Replaces an existing file.

    .EXAMPLE
        Export-GitHubStar cpzjunior -Path stars.csv

        Saves every star as CSV.

    .EXAMPLE
        ghx stars.csv

        Same as above, for the user in $env:REPOSTARS_USER.

    .EXAMPLE
        $stars = Get-GitHubStar cpzjunior
        $stars | ghx stars.md
        $stars | ghx stars.txt

        Reads the stars once and saves two formats.
    #>
    [Alias('ghx')]
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'User')]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Position = 0)]
        [string]$User,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [PSTypeName('RepoStars.Star')]
        [object]$InputObject,

        [Parameter(Position = 1)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(ParameterSetName = 'User')]
        [Alias('f')]
        [datetime]$FromDate,

        [Parameter(ParameterSetName = 'User')]
        [Alias('a')]
        [switch]$Archived,

        [Parameter(ParameterSetName = 'User')]
        [Alias('i')]
        [datetime]$InactiveSince,

        [Parameter(ParameterSetName = 'User')]
        [ValidateRange(1, 100000)]
        [Alias('s')]
        [int]$StartPage,

        [switch]$Force
    )

    begin {
        $ErrorActionPreference = 'Stop'

        # "ghx stars.csv" gives only the file. A user name never has a dot.
        if (-not $Path -and $User -like '*.*') {
            $Path = $User
            $User = ''
        }
        if (-not $Path) { throw 'No file given. Use a path ending in .csv, .md, or .txt.' }
        $piped = $MyInvocation.ExpectingInput
        if ($piped -and $User) { throw 'Give a user name or stars from the pipeline, not both.' }

        # Everything about the file is checked before any request is spent.
        $file = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        $extension = [System.IO.Path]::GetExtension($file).ToLowerInvariant()
        if ($extension -notin '.csv', '.md', '.txt') { throw "Unsupported format '$extension'. Use .csv, .md, or .txt." }
        if (-not (Test-Path -LiteralPath (Split-Path -Parent $file) -PathType Container)) { throw "Folder not found: $(Split-Path -Parent $file)" }
        if (Test-Path -LiteralPath $file -PathType Container) { throw "The path is a folder: $file" }
        if ((Test-Path -LiteralPath $file) -and -not $Force) { throw "The file already exists: $file. Use -Force to replace it." }

        $proceed = $PSCmdlet.ShouldProcess($file, 'Export GitHub stars')
        $stars = New-Object System.Collections.Generic.List[object]
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'InputObject') { $stars.Add($InputObject) }
    }

    end {
        if (-not $proceed) { return }

        # An empty pipeline, such as a filter without results, is not a request for the default user.
        if ($PSCmdlet.ParameterSetName -eq 'User' -and -not $piped) {
            $query = @{}
            if ($User) { $query.User = $User }
            foreach ($name in 'FromDate', 'Archived', 'InactiveSince', 'StartPage') {
                if ($PSBoundParameters.ContainsKey($name)) { $query[$name] = $PSBoundParameters[$name] }
            }
            foreach ($star in Get-GitHubStar @query) { $stars.Add($star) }
        }

        if ($stars.Count -eq 0) {
            Write-Warning 'No stars to export. No file was created.'
            return
        }

        $items = $stars.ToArray()
        $lines = switch ($extension) {
            '.csv' { Format-StarCsv -Star $items }
            '.md' { Format-StarMarkdown -Star $items }
            '.txt' { $items.Url }
        }

        # Excel needs the byte order mark to recognize UTF-8 in a CSV file.
        $encoding = New-Object System.Text.UTF8Encoding -ArgumentList ($extension -eq '.csv')
        [System.IO.File]::WriteAllLines($file, [string[]]@($lines), $encoding)
        Get-Item -LiteralPath $file
    }
}
