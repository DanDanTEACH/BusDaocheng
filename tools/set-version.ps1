param([Parameter(Mandatory=$true)][ValidatePattern('^(?:0\.(?:0[1-9]|[1-9])|[1-9]\.[0-9])$')][string]$Version)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$old=[System.IO.File]::ReadAllText((Join-Path $root 'version.json'),[System.Text.Encoding]::UTF8) | ConvertFrom-Json
function Get-VersionOrder([string]$value){
 if($value -match '^0\.0([1-9])$'){return [int]$Matches[1]}
 if($value -match '^(?<major>[0-9]+)\.(?<minor>[0-9])$'){return ([int]$Matches.major)*10+([int]$Matches.minor)+9}
 throw "Unsupported product version format: $value"
}
function Format-VersionOrder([int]$order){
 if($order -le 9){return '0.0'+$order}
 $units=$order-9
 return [math]::Floor($units/10).ToString()+'.'+($units%10)
}
$oldOrder=Get-VersionOrder $old.version
$newOrder=Get-VersionOrder $Version
if($newOrder -ne $oldOrder+1){
 $expectedOrder=$oldOrder+1
 if($expectedOrder -le 9){$expected='0.0'+$expectedOrder}else{$units=$expectedOrder-9;$expected=[math]::Floor($units/10).ToString()+'.'+($units%10)}
 throw "Next version must be $expected."
}
if($newOrder -le 9){$platformVersion="0.0.$newOrder"}else{$units=$newOrder-9;$major=[math]::Floor($units/10);$minor=$units%10;$platformVersion="$major.$minor.0"}
$next=[ordered]@{version=$Version;flutterVersion=$platformVersion;build=([int]$old.build+1)}
$files=git -C $root ls-files
foreach($relative in $files){
 if($relative -in @('AGENTS.md','tools/set-version.ps1') -or $relative -match '(^|/)(assets|res)/' -or $relative -notmatch '\.(md|html|ps1|xml|kts|dart|json|cpp|rc|yaml|yml|pbxproj)$' -or $relative -eq 'pubspec.lock'){continue}
 $file=Join-Path $root $relative
 $text=[System.IO.File]::ReadAllText($file,[System.Text.Encoding]::UTF8)
 $text=$text.Replace("$($old.flutterVersion)+$($old.build)","$($next.flutterVersion)+$($next.build)")
 $text=$text.Replace("建置號 $($old.build)","建置號 $($next.build)")
 $text=$text.Replace((($old.flutterVersion.Split('.') -join ',')+','+$old.build),(($next.flutterVersion.Split('.') -join ',')+','+$next.build))
 $publicPattern='(?<![0-9.])'+[regex]::Escape($old.version)+'(?![0-9.])'
 $text=[regex]::Replace($text,$publicPattern,[System.Text.RegularExpressions.MatchEvaluator]{param($match)$Version})
 if($relative -eq 'VERSIONING.md'){
  $followingVersion=Format-VersionOrder ($newOrder+1)
  $text=[regex]::Replace($text,'(?m)^目前穩定版本為 .*$',"目前穩定版本為 **$Version**。下一個版本使用 **$followingVersion**，之後依序遞增。")
  $text=[regex]::Replace($text,'(?m)^- Flutter 與 Apple 平台使用三段式版本：.*$',"- Flutter 與 Apple 平台使用三段式版本：對外版本 $Version 對應 $($next.flutterVersion)。")
  $text=[regex]::Replace($text,'(?m)^- 版本來源是 `version\.json`。.*$',"- 版本來源是 ``version.json``。目前 $Version 的建置號為 $($next.build)；下一版可執行 ``tools/set-version.ps1 -Version $followingVersion``。")
 }
 if($relative -eq 'flutter_app/pubspec.yaml'){$text=[regex]::Replace($text,'(?m)^version: .*$',"version: $($next.flutterVersion)+$($next.build)")}
 if($relative -eq 'flutter_app/ios/Runner.xcodeproj/project.pbxproj'){$text=$text.Replace("MARKETING_VERSION = $($old.flutterVersion);","MARKETING_VERSION = $($next.flutterVersion);")}
 if($relative -eq 'android/AndroidManifest.xml'){$text=[regex]::Replace($text,'versionCode="\d+"',"versionCode=`"$($next.build)`"")}
 [System.IO.File]::WriteAllText($file,$text,[System.Text.UTF8Encoding]::new($false))
}
$json=$next | ConvertTo-Json
[System.IO.File]::WriteAllText((Join-Path $root 'version.json'),$json,[System.Text.UTF8Encoding]::new($false))
Write-Output "Version $Version; platform version $($next.flutterVersion); build $($next.build)"
