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
        GitHub user name.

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
        Export-GitHubStar octocat -Path stars.csv

        Saves every star as CSV.

    .EXAMPLE
        $stars = Get-GitHubStar octocat
        $stars | Export-GitHubStar -Path stars.md
        $stars | Export-GitHubStar -Path stars.txt

        Reads the stars once and saves two formats.
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'User')]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'User')]
        [string]$User,

        [Parameter(Mandatory, ValueFromPipeline, ParameterSetName = 'InputObject')]
        [PSTypeName('RepoStars.Star')]
        [object]$InputObject,

        [Parameter(Mandatory, Position = 1, ParameterSetName = 'User')]
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'InputObject')]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(ParameterSetName = 'User')]
        [datetime]$FromDate,

        [Parameter(ParameterSetName = 'User')]
        [switch]$Archived,

        [Parameter(ParameterSetName = 'User')]
        [datetime]$InactiveSince,

        [Parameter(ParameterSetName = 'User')]
        [ValidateRange(1, 100000)]
        [int]$StartPage,

        [switch]$Force
    )

    begin {
        $ErrorActionPreference = 'Stop'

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

        if ($PSCmdlet.ParameterSetName -eq 'User') {
            $query = @{ User = $User }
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
