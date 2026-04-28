$__extractedFunctionName = 'remenu'
$__extractedCommandName = 'remenu'
$__extractedScriptPath = $PSCommandPath
$__extractedArgs = @($args)
if ($__extractedArgs -contains '-SelfTest') {
    [pscustomobject]@{
        Function = $__extractedFunctionName
        Command = $__extractedCommandName
        Script = $__extractedScriptPath
        Exists = [bool](Test-Path -LiteralPath $__extractedScriptPath)
        Mode = 'SelfTest'
    } | ConvertTo-Json -Compress
    return
}

function remenu {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Target,

        [string]$Tag
    )

    try {
        Initialize-BackupDockerEnvironment

        $targetValue = $Target.Trim()
        if (-not $targetValue) {
            throw "Usage: remenu <path-or-repo> [tag]"
        }

        $repoSlug = $null
        $sourcePath = $null
        $candidateSourcePath = $null

        if ($targetValue -match '^[A-Za-z]:[\\/]') {
            $sourcePath = if (Test-Path -LiteralPath $targetValue -PathType Container) {
                (Resolve-Path -LiteralPath $targetValue).Path
            } else {
                [System.IO.Path]::GetFullPath($targetValue)
            }
            $repoSlug = Get-BackupDockerRepoSlug -Path $sourcePath
        } else {
            $repoSlug = Get-BackupDockerRepoSlugFromReference -Reference $targetValue
            $candidateSourcePath = Get-BackupDockerRegisteredSourcePath -RepoSlug $repoSlug
            if (-not $candidateSourcePath) {
                $candidateSourcePath = Get-BackupDockerKnownPathForRepoSlug -RepoSlug $repoSlug
            }

            if ($candidateSourcePath) {
                Write-Host "[remenu] local sync target candidate: $candidateSourcePath" -ForegroundColor DarkCyan
                if (-not ($candidateSourcePath.ToLowerInvariant() -match '^[a-z]:\\backup(\\|$)')) {
                    $sourcePath = $candidateSourcePath
                }
            } else {
                Write-Host "[remenu] local sync target: resolving from image metadata..." -ForegroundColor DarkCyan
            }

            $previewTargetPath = if ($candidateSourcePath) { $candidateSourcePath } else { Join-Path 'F:\backup' $repoSlug }
            Write-Host "[remenu] immediate target preview: $previewTargetPath" -ForegroundColor Cyan
        }

        $repository = Get-BackupDockerRepositoryFromSlug -RepoSlug $repoSlug
        $resolvedTag = if ($Tag) { $Tag.Trim() } else { Get-BackupDockerLatestRemoteTag -RepoSlug $repoSlug }
        if (-not $resolvedTag) {
            throw "No Docker Hub tag was found for $repoSlug."
        }
        $imageRef = "$repository`:$resolvedTag"

        [void](Wait-BackupDockerDesktopReady -TimeoutSeconds 180)

        if (-not $sourcePath) {
            $imageSourcePath = Get-BackupDockerSourcePathFromImageRef -ImageRef $imageRef
            if ($imageSourcePath) {
                try {
                    $sourcePath = [System.IO.Path]::GetFullPath($imageSourcePath)
                } catch {
                    $sourcePath = $imageSourcePath
                }

                Register-BackupDockerSourcePath -RepoSlug $repoSlug -Path $sourcePath
            }

            if (-not $sourcePath) {
                if ($candidateSourcePath -and -not ($candidateSourcePath.ToLowerInvariant() -match '^[a-z]:\\backup(\\|$)')) {
                    $sourcePath = $candidateSourcePath
                }
                else {
                    $sourcePath = Join-Path 'F:\backup' $repoSlug
                }
            }
        }

        Write-Host "[remenu] syncing locally to: $sourcePath" -ForegroundColor Cyan

        if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $sourcePath -Force
            Write-Host "[remenu] Created destination: $sourcePath" -ForegroundColor Yellow
        }

        $sourcePath = (Resolve-Path -LiteralPath $sourcePath).Path

        if (-not $sourcePath) {
            throw "No local source-path mapping was found for repo '$repoSlug'. Run menu from the source folder once so the exact path can be recorded."
        }

        $imageRef = "$repository`:$resolvedTag"
        $result = Invoke-BackupDockerImageRestore -ImageRef $imageRef -SourcePath $sourcePath -DestinationPath $sourcePath
    } catch {
        Write-Error $_.Exception.Message
        return
    }

    if (-not $result) { return }

    [pscustomobject]@{
        SourcePath = $sourcePath
        DestinationPath = $result.DestinationPath
        Repository = $repository
        Tag = $resolvedTag
        ImageRef = $imageRef
    }
}

& $__extractedCommandName @__extractedArgs