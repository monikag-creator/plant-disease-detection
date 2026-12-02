$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$dataset = Join-Path $project 'dataset'
$report = Join-Path $project 'logs\final_dataset_validation.txt'
$yamlPath = Join-Path $dataset 'data.yaml'
$yaml = Get-Content $yamlPath
$text = $yaml -join "`n"
$ncMatch = [regex]::Match($text, '(?m)^nc:\s*(\d+)')
$names = @($yaml | Where-Object { $_ -match '^\s*-\s' } | ForEach-Object { ($_ -replace '^\s*-\s*','').Trim() })
if (!$ncMatch.Success -or [int]$ncMatch.Groups[1].Value -ne 30 -or $names.Count -ne 30) { throw 'data.yaml must declare nc=30 and exactly 30 names' }
$paths = @{}
foreach ($key in @('train','val','test')) {
  $match = [regex]::Match($text, "(?m)^${key}:\s*(.+?)\s*$")
  if (!$match.Success) { throw "data.yaml missing $key path" }
  $resolved = Join-Path $dataset $match.Groups[1].Value.Trim('"')
  if (!(Test-Path $resolved -PathType Container)) { throw "Missing dataset path: $resolved" }
  $paths[$key] = (Resolve-Path $resolved).Path
}
$results = [System.Collections.Generic.List[string]]::new()
$issues = [System.Collections.Generic.List[string]]::new()
$sumImages=0; $sumLabels=0; $sumBoxes=0; $sumEmpty=0
foreach ($split in @('train','valid','test')) {
  $key = if ($split -eq 'valid') { 'val' } else { $split }
  $images = @(Get-ChildItem $paths[$key] -File -Recurse | Where-Object { $_.Extension -match '^\.(jpg|jpeg|png|bmp|tif|tiff|webp)$' })
  $labelDir = Join-Path (Split-Path $paths[$key] -Parent) 'labels'
  $labels = @(Get-ChildItem $labelDir -File -Recurse -Filter '*.txt')
  $map = @{}; foreach($label in $labels){$map[$label.BaseName]=$label}
  $boxes=0; $empty=0
  foreach($image in $images){
    if(!$map.ContainsKey($image.BaseName)){$issues.Add("missing label: $($image.FullName)");continue}
    try{$content=[IO.File]::ReadAllText($map[$image.BaseName].FullName)}catch{$issues.Add("unreadable label: $($map[$image.BaseName].FullName): $($_.Exception.Message)");continue}
    if(!$content.Trim()){$empty++;continue}
    foreach($line in ($content -split "`r?`n")){
      if(!$line.Trim()){continue};$fields=$line.Trim() -split '\s+'
      if($fields.Count -ne 5){$issues.Add("malformed row: $($map[$image.BaseName].FullName)");continue}
      $classId=0;if(![int]::TryParse($fields[0],[ref]$classId)-or $classId -lt 0 -or $classId -ge 30){$issues.Add("invalid class id: $($map[$image.BaseName].FullName)");continue}
      $coords=@();$valid=$true
      foreach($field in $fields[1..4]){$number=0.0;if(![double]::TryParse($field,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number)-or $number -lt 0 -or $number -gt 1){$valid=$false};$coords+=$number}
      if(!$valid -or $coords[2] -le 0 -or $coords[3] -le 0){$issues.Add("invalid box: $($map[$image.BaseName].FullName)")}
      $boxes++
    }
  }
  $results.Add("$split images=$($images.Count) labels=$($labels.Count) boxes=$boxes empty_labels=$empty")
  $sumImages+=$images.Count;$sumLabels+=$labels.Count;$sumBoxes+=$boxes;$sumEmpty+=$empty
}
$results.Add("TOTAL images=$sumImages labels=$sumLabels boxes=$sumBoxes empty_labels=$sumEmpty class_names=$($names.Count) nc=$($ncMatch.Groups[1].Value)")
$results.Add("YAML train=$($paths.train) val=$($paths.val) test=$($paths.test)")
$results.Add("ISSUES=$($issues.Count)")
$results.AddRange($issues)
[IO.File]::WriteAllLines($report,$results)
Get-Content $report
