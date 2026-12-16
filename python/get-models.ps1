# Downloads the two face models (InsightFace buffalo_s, non-commercial use) into models\.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$models = Join-Path $here 'models'
New-Item -ItemType Directory -Force -Path $models | Out-Null
$wanted = @{
  'det_500m.onnx' = '5e4447f50245bbd7966bd6c0fa52938c61474a04ec7def48753668a9d8b4ea3a'
  '2d106det.onnx' = 'f001b856447c413801ef5c42091ed0cd516fcd21f2d6b79635b1e733a7109dbf'
}
$zip = Join-Path $env:TEMP 'andycam-buffalo_s.zip'
Write-Host 'Downloading the face models (about 120 MB, once)...'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/deepinsight/insightface/releases/download/v0.7/buffalo_s.zip' -OutFile $zip
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($zip)
try {
  foreach ($entry in $archive.Entries) {
    if ($wanted.ContainsKey($entry.Name)) {
      [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $models $entry.Name), $true)
    }
  }
} finally { $archive.Dispose() }
Remove-Item $zip
foreach ($name in $wanted.Keys) {
  $hash = (Get-FileHash -Algorithm SHA256 (Join-Path $models $name)).Hash.ToLower()
  if ($hash -ne $wanted[$name]) { throw "$name is damaged (checksum). Run setup.bat again." }
}
Write-Host 'Face models ready.'
