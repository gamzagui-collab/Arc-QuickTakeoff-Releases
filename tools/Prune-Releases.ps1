#requires -Version 7.4
param([string]$ExpectedTag,[string]$GhPath,[switch]$DryRun)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'GitHub.Common.ps1')
. (Join-Path $PSScriptRoot 'ReleaseRetention.ps1')
$repo='gamzagui-collab/Arc-QuickTakeoff-Releases'
$trust=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'update-trust.json') -Raw | ConvertFrom-Json
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('arc-retention-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
 Initialize-ReleaseGitHub $GhPath;Assert-WindowsReleaseRepository
 $latest=Get-ReleaseGitHub "repos/$repo/releases/latest"
 if(!$ExpectedTag){$ExpectedTag=$latest.tag_name}
 if($latest.tag_name -cne $ExpectedTag){throw '배포 중 최신 버전이 변경되어 정리를 중단합니다.'}
 $pages=Invoke-ReleaseGitHub '릴리스 목록' @('api','--hostname','github.com','--method','GET','--paginate','--slurp',"repos/$repo/releases?per_page=100") | ConvertFrom-Json -AsHashtable -NoEnumerate
 $releases=@(foreach($page in $pages){foreach($item in $page){$item}})
 $plan=Get-WindowsRetentionPlan $releases $ExpectedTag
 foreach($item in @($plan.Keep)+@($plan.Remove)) {
  $assets=@($item.assets | Where-Object name -CEQ 'arc-quicktakeoff-windows.json')
  if($assets.Count -ne 1 -or $assets[0].state -cne 'uploaded' -or $assets[0].size -gt 32KB){throw '릴리스 업데이트 정보가 없거나 다릅니다.'}
  $path=Join-Path $scratch "$($item.id).json"
  & $script:ReleaseGh api --hostname github.com --method GET --header 'Accept: application/octet-stream' "repos/$repo/releases/assets/$($assets[0].id)" 2>$null > $path
  if($LASTEXITCODE){throw '릴리스 업데이트 정보를 내려받지 못했습니다.'}
  $manifest=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
  Assert-SignedWindowsManifest $manifest $trust.publicKey $item.tag_name
  $packages=@($item.assets | Where-Object name -CEQ $manifest.archiveName)
  if($packages.Count -ne 1 -or $packages[0].state -cne 'uploaded' -or $packages[0].size -ne $manifest.archiveBytes -or
     $packages[0].digest -ine "sha256:$($manifest.archiveSha256)"){throw '릴리스 ZIP의 크기·해시가 배포 서명과 다릅니다.'}
 }
 $removed=@()
 foreach($item in $plan.Remove) {
  $current=$null
  try{$current=Get-ReleaseGitHub "repos/$repo/releases/$($item.id)"}
  catch{
   $remaining=Get-ReleaseGitHub "repos/$repo/releases?per_page=100"
   if(@($remaining | Where-Object id -EQ $item.id).Count){throw}
   # Another authorized retention run may already have removed this release.
  }
  if($null -eq $current){
   if(!$DryRun){
    try{$null=Invoke-ReleaseGitHub "이미 정리된 릴리스 태그 삭제 $($item.tag_name)" @('api','--hostname','github.com','--method','DELETE',"repos/$repo/git/refs/tags/$($item.tag_name)")}
    catch{if(@((Get-ReleaseGitHub "repos/$repo/git/matching-refs/tags/$($item.tag_name)") | Where-Object ref -CEQ "refs/tags/$($item.tag_name)").Count){throw}}
   }
   $removed+=$item.tag_name;continue
  }
  if($current.tag_name -cne $item.tag_name -or $current.draft -or $current.updated_at -cne $item.updated_at){throw '정리 대상이 확인 후 변경되었습니다.'}
  if(!$DryRun){
   try{$null=Invoke-ReleaseGitHub "오래된 릴리스 삭제 $($item.tag_name)" @('api','--hostname','github.com','--method','DELETE',"repos/$repo/releases/$($item.id)")}
   catch{if(@((Get-ReleaseGitHub "repos/$repo/releases?per_page=100") | Where-Object id -EQ $item.id).Count){throw}}
   try{$null=Invoke-ReleaseGitHub "오래된 릴리스 태그 삭제 $($item.tag_name)" @('api','--hostname','github.com','--method','DELETE',"repos/$repo/git/refs/tags/$($item.tag_name)")}
   catch{if(@((Get-ReleaseGitHub "repos/$repo/git/matching-refs/tags/$($item.tag_name)") | Where-Object ref -CEQ "refs/tags/$($item.tag_name)").Count){throw}}
  }
  $removed+= $item.tag_name
 }
 [ordered]@{repository=$repo;keep=@($plan.Keep | ForEach-Object tag_name);removed=$removed;dryRun=[bool]$DryRun} | ConvertTo-Json
} finally {
 Clear-ReleaseGitHub
 # Only this invocation's fixed-prefix scratch directory is removed.
 $resolved=[IO.Path]::GetFullPath($scratch);$tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
 if($resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($resolved).StartsWith('arc-retention-')){Remove-Item -LiteralPath $resolved -Recurse -Force}
}

