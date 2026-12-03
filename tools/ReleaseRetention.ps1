function Get-WindowsRetentionPlan([object[]]$Releases,[string]$CurrentTag) {
 $stable=@($Releases | Where-Object {!$_.draft})
 foreach($item in $stable) {
  if($item.prerelease -or $item.tag_name -cnotmatch '^v(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$' -or
     !$item.body -or !$item.body.Contains('<!-- Arc.QuickTakeoff.Windows -->')){throw '다른 제품이거나 확인하지 않은 릴리스가 있습니다. 자동 정리를 중단합니다.'}
 }
 $ordered=@($stable | Sort-Object -Property @{Expression={[version]$_.tag_name.Substring(1)};Descending=$true})
 if(!$ordered.Count -or $ordered[0].tag_name -cne $CurrentTag){throw '새 릴리스가 최신 공개 버전이 아니므로 정리하지 않습니다.'}
 if(@($ordered | Group-Object tag_name | Where-Object Count -gt 1).Count){throw '중복 버전이 있습니다.'}
 [pscustomobject]@{Keep=@($ordered | Select-Object -First 3);Remove=@($ordered | Select-Object -Skip 3)}
}
function Assert-SignedWindowsManifest([System.Collections.IDictionary]$Manifest,[string]$PublicKey,[string]$Tag) {
 $m=$Manifest
 if($m.schemaVersion -ne 1 -or $m.product -cne 'Arc.QuickTakeoff.Windows' -or $m.repository -cne 'gamzagui-collab/Arc-QuickTakeoff-Releases' -or
    $m.repositoryId -ne 1481563155 -or $m.version -cnotmatch '^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$' -or
    $Tag -cne "v$($m.version)" -or $m.archiveName -cne "Arcad-QuickTakeoff-$($m.version)-win-x64.zip" -or $m.archiveBytes -lt 1 -or $m.archiveBytes -gt 256MB -or
    $m.archiveSha256 -cnotmatch '^[A-Fa-f0-9]{64}$' -or $m.executableSha256 -cnotmatch '^[A-Fa-f0-9]{64}$'){throw '정리 대상의 서명된 제품·버전 정보가 다릅니다.'}
 $lines=@($m.product,'1',$m.repository,'1481563155',$m.version,$m.archiveName,([long]$m.archiveBytes).ToString([cultureinfo]::InvariantCulture),$m.archiveSha256.ToUpperInvariant(),$m.executableSha256.ToUpperInvariant())
 $payload=[Text.Encoding]::UTF8.GetBytes(($lines -join "`n")+"`n")
 $rsa=[Security.Cryptography.RSA]::Create()
 try {$read=0;$rsa.ImportSubjectPublicKeyInfo([Convert]::FromBase64String($PublicKey),[ref]$read)
  if(!$rsa.VerifyData($payload,[Convert]::FromBase64String($m.signature),[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){throw '정리 대상의 배포 서명이 다릅니다.'}
 } finally {$rsa.Dispose()}
}
