$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$out = 'eda\samples\final_review'
New-Item -ItemType Directory -Force $out | Out-Null
Get-ChildItem $out -Filter '*.jpg' -ErrorAction SilentlyContinue | Remove-Item -Force
$names = @(Get-Content dataset\data.yaml | Where-Object { $_ -match '^\s*-\s' } | ForEach-Object { ($_ -replace '^\s*-\s*','').Trim() })
$items = [System.Collections.Generic.List[object]]::new()
foreach ($e in (Import-Csv eda\reports\data_quality_report.csv | Where-Object Check -eq 'Empty label file')) {
  $ip = [IO.Path]::ChangeExtension(($e.File -replace '\\labels\\','\images\'), '.jpg')
  $items.Add([pscustomobject]@{ Image=$ip; Label=''; Name="EMPTY $([IO.Path]::GetFileName($ip))" })
}
foreach ($rel in @('image_0828','image_1078','image_0006','image_0067','image_0154','image_0891')) {
  $ip = "dataset\train\images\$rel.jpg"
  $items.Add([pscustomobject]@{ Image=(Resolve-Path $ip).Path; Label="dataset\train\labels\$rel.txt"; Name="RARE $rel.jpg" })
}
$items.Add([pscustomobject]@{Image=(Resolve-Path 'dataset\train\images\image_0179.jpg').Path;Label='dataset\train\labels\image_0179.txt';Name='42 OBJECTS image_0179.jpg'})
$allBoxes = [System.Collections.Generic.List[object]]::new()
foreach ($sp in @('train','valid','test')) {
  foreach ($lab in Get-ChildItem "dataset\$sp\labels" -Filter '*.txt') {
    try { $lines=[IO.File]::ReadAllLines($lab.FullName) } catch { continue }
    foreach ($line in $lines) {
      $v=$line -split '\s+'
      if ($v.Count -ne 5) { continue }
      $w=[double]$v[3]; $h=[double]$v[4]; $x=[double]$v[1]; $y=[double]$v[2]
      $edges=@(($x-$w/2),(1-($x+$w/2)),($y-$h/2),(1-($y+$h/2)))
      $allBoxes.Add([pscustomobject]@{ Image="dataset\$sp\images\$($lab.BaseName).jpg"; Label=$lab.FullName; Area=$w*$h; Ratio=($w/[Math]::Max($h,0.000001)); Edge=($edges|Measure-Object -Minimum).Minimum })
    }
  }
}
foreach ($spec in @(@{Rows=($allBoxes|Sort-Object Area);Name='EXTREME smallest area'},@{Rows=($allBoxes|Sort-Object Area -Descending);Name='EXTREME largest area'},@{Rows=($allBoxes|Sort-Object Ratio -Descending);Name='EXTREME aspect ratio'},@{Rows=($allBoxes|Sort-Object Edge);Name='EXTREME edge position'})) {
  $row=$spec.Rows|Select-Object -First 1
  if ($row) { $items.Add([pscustomobject]@{Image=(Resolve-Path $row.Image).Path;Label=$row.Label;Name=($spec.Name+' '+[IO.Path]::GetFileName($row.Image))}) }
}
foreach ($it in $items) {
  if (!(Test-Path $it.Image)) { continue }
  $im = [Drawing.Bitmap]::new($it.Image)
  $g = [Drawing.Graphics]::FromImage($im)
  $pen = [Drawing.Pen]::new([Drawing.Color]::Lime, 2)
  $font = [Drawing.Font]::new('Arial', 8)
  if ($it.Label -and (Test-Path $it.Label)) {
    try { $lines = [IO.File]::ReadAllLines((Resolve-Path $it.Label).Path) } catch { $lines = @() }
    foreach ($line in $lines) {
      $v = $line -split '\s+'
      if ($v.Count -ne 5) { continue }
      $x=[double]$v[1]*$im.Width; $y=[double]$v[2]*$im.Height; $w=[double]$v[3]*$im.Width; $h=[double]$v[4]*$im.Height
      $g.DrawRectangle($pen,[single]($x-$w/2),[single]($y-$h/2),[single]$w,[single]$h)
      $g.DrawString("$($v[0]): $($names[[int]$v[0]])",$font,[Drawing.Brushes]::Lime,[single]($x-$w/2),[single][Math]::Max(0,$y-$h/2-10))
    }
  }
  $g.FillRectangle([Drawing.Brushes]::Black,0,0,$im.Width,20)
  $g.DrawString($it.Name,[Drawing.Font]::new('Arial',12,[Drawing.FontStyle]::Bold),[Drawing.Brushes]::White,3,2)
  $baseName = $it.Name -replace '[^A-Za-z0-9_.-]','_'
  if ($baseName.EndsWith('.jpg')) { $baseName = $baseName.Substring(0,$baseName.Length-4) }
  $dest=Join-Path $out ($baseName+'.jpg')
  $im.Save($dest,[Drawing.Imaging.ImageFormat]::Jpeg)
  $g.Dispose(); $im.Dispose()
}
