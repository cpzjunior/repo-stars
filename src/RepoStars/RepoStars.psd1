@{
    RootModule           = 'RepoStars.psm1'
    ModuleVersion        = '1.1.0'
    GUID                 = 'ac912881-0e9a-4216-bd32-4e3af6775ecc'
    Author               = 'Carlos Zanoveli'
    Copyright            = '(c) 2026 Carlos Zanoveli. Licensed under the MIT License.'
    Description          = 'PowerShell module to list, filter, and export GitHub stars to CSV, Markdown, or plain URLs. Finds archived and inactive repositories. No token, no dependencies.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FormatsToProcess     = @('RepoStars.Format.ps1xml')
    FunctionsToExport    = @('Get-GitHubStar', 'Export-GitHubStar')
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @('ghs', 'ghx')
    PrivateData          = @{
        PSData = @{
            Tags       = @('github', 'stars', 'export', 'csv', 'markdown')
            LicenseUri = 'https://github.com/cpzjunior/repo-stars/blob/main/LICENSE'
            ProjectUri = 'https://github.com/cpzjunior/repo-stars'
        }
    }
}
