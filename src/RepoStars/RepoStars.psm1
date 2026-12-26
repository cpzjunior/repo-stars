# RepoStars - list, filter, and export GitHub stars.

# The only host this module talks to.
$script:ApiRoot = 'https://api.github.com'

# Requests left unspent on purpose, so the module never drains the hourly
# limit shared by everything else that uses the same IP address.
$script:RequestReserve = 5

# Set when GitHub asks to wait. No request is sent before this moment.
$script:BlockedUntil = [datetime]::MinValue

$script:HttpClient = $null

$privateFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -ErrorAction Stop)
$publicFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -ErrorAction Stop)

foreach ($file in @($privateFiles + $publicFiles)) {
    try {
        . $file.FullName
    }
    catch {
        throw "RepoStars: failed to load $($file.Name): $_"
    }
}

Export-ModuleMember -Function $publicFiles.BaseName -Alias 'ghs', 'ghx'
