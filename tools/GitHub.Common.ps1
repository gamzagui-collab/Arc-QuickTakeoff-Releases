#requires -Version 7.4
Set-StrictMode -Version Latest
$script:ReleaseGh=$null
$script:TemporaryGhToken=$false
function Initialize-ReleaseGitHub([string]$GhPath) {
 if($GhPath){$script:ReleaseGh=(Get-Item -LiteralPath $GhPath).FullName}
 else {
  $installed=Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if($installed){$script:ReleaseGh=$installed.Source}
  else {
   $workspace=Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
   $base=Join-Path $workspace 'ArcadView-ProCad-Android/artifacts/github-internal-release'
   $portable=Join-Path $base 'tools/bin/gh.exe'
   $identity=Get-Content -LiteralPath (Join-Path $base 'github-cli-identity.json') -Raw | ConvertFrom-Json
   if((Get-FileHash -LiteralPath $portable).Hash -cne $identity.binarySha256){throw 'GitHub CLI 검증에 실패했습니다.'}
   $script:ReleaseGh=$portable
  }
 }
 if($env:GH_TOKEN -or $env:GITHUB_TOKEN){return}
 & $script:ReleaseGh api --hostname github.com user 1>$null 2>$null
 if(!$LASTEXITCODE){return}
 $oldInteractive=$env:GCM_INTERACTIVE;$oldPrompt=$env:GIT_TERMINAL_PROMPT
 try {
  $env:GCM_INTERACTIVE='Never';$env:GIT_TERMINAL_PROMPT='0'
  $response=@("protocol=https`nhost=github.com`nusername=gamzagui-collab`n`n" | & git credential-manager get 2>$null)
  if($LASTEXITCODE){throw '사용 가능한 GitHub 인증이 없습니다.'}
  $password=@($response | Where-Object {$_ -cmatch '^password=.+$'})
  if($password.Count -ne 1){throw '사용 가능한 GitHub 인증이 없습니다.'}
  $env:GH_TOKEN=$password[0].Substring(9);$script:TemporaryGhToken=$true
 } finally {$env:GCM_INTERACTIVE=$oldInteractive;$env:GIT_TERMINAL_PROMPT=$oldPrompt}
}
function Clear-ReleaseGitHub {if($script:TemporaryGhToken){$env:GH_TOKEN=$null;$script:TemporaryGhToken=$false}}
function Invoke-ReleaseGitHub([string]$Operation,[string[]]$Arguments) {
 $result=@(& $script:ReleaseGh @Arguments 2>$null)
 if($LASTEXITCODE){throw "GitHub 작업 실패: $Operation (exit $LASTEXITCODE)"}
 $result -join "`n"
}
function Get-ReleaseGitHub([string]$Endpoint) {
 $json=Invoke-ReleaseGitHub 'API 조회' @('api','--hostname','github.com','--method','GET',$Endpoint)
 ConvertFrom-Json -InputObject $json -AsHashtable -NoEnumerate
}
function Assert-WindowsReleaseRepository {
 $repo=Get-ReleaseGitHub 'repos/gamzagui-collab/Arc-QuickTakeoff-Releases'
 if($repo.id -ne 1481563155 -or $repo.full_name -cne 'gamzagui-collab/Arc-QuickTakeoff-Releases' -or $repo.private -or $repo.archived -or $repo.default_branch -cne 'main') {throw 'Windows 릴리스 저장소의 식별자·공개 설정이 다릅니다.'}
}
