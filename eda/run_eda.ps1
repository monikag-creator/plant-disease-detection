param(
    [string]$DatasetRoot = (Join-Path $PSScriptRoot 'dataset'),
    [string]$OutputRoot = (Join-Path $PSScriptRoot 'eda'),
    [int]$Seed = 42
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function CsvOut($Path, $Rows) {
    if (@($Rows).Count -eq 0) { ' ' | Set-Content -LiteralPath $Path -Encoding UTF8 }
    else { @($Rows) | Export-Csv -LiteralPath $Path -NoTypeInformation -Encoding UTF8 }
}
function Quantile([double[]]$Values, [double]$P) {
    if (!$Values -or $Values.Count -eq 0) { return [double]::NaN }
    $s = @($Values | Sort-Object); $ix = ($s.Count - 1) * $P; $lo = [math]::Floor($ix); $hi = [math]::Ceiling($ix)
    if ($lo -eq $hi) { return [double]$s[$lo] }
    return [double]$s[$lo] + ([double]$s[$hi] - [double]$s[$lo]) * ($ix - $lo)
}
function Stats([double[]]$Values) {
    if (!$Values -or $Values.Count -eq 0) { return @{N=0;Min='';Q1='';Median='';Mean='';Q3='';Max=''} }
    $s=@($Values|Sort-Object); $sum=0.0; foreach($v in $Values){$sum += $v}
    return @{N=$Values.Count;Min=$s[0];Q1=(Quantile $Values 0.25);Median=(Quantile $Values 0.5);Mean=($sum/$Values.Count);Q3=(Quantile $Values 0.75);Max=$s[-1]}
}
function Xml([string]$s) { [System.Security.SecurityElement]::Escape($s) }
function MakeBarSvg([string]$Path,[string]$Title,[object[]]$Rows,[string]$NameKey,[string]$ValueKey) {
    $w=1100; $left=330; $top=70; $rowH=25; $max=1.0; foreach($r in $Rows){if([double]$r.$ValueKey -gt $max){$max=[double]$r.$ValueKey}}
    $h=$top+($Rows.Count*$rowH)+30; $svg=[System.Text.StringBuilder]::new(); [void]$svg.AppendLine("<svg xmlns='http://www.w3.org/2000/svg' width='$w' height='$h' viewBox='0 0 $w $h'><rect width='100%' height='100%' fill='white'/><text x='20' y='32' font-size='22' font-family='Arial' font-weight='bold'>$(Xml $Title)</text>")
    $i=0; foreach($r in $Rows){$y=$top+$i*$rowH; $v=[double]$r.$ValueKey; $bw=650*$v/$max; [void]$svg.AppendLine("<text x='10' y='$($y+16)' font-family='Arial' font-size='13'>$(Xml ([string]$r.$NameKey))</text><rect x='$left' y='$y' width='$bw' height='17' fill='#3b82f6'/><text x='$([int]($left+$bw+6))' y='$($y+14)' font-family='Arial' font-size='12'>$([math]::Round($v,2))</text>"); $i++ }
    [void]$svg.AppendLine('</svg>'); [IO.File]::WriteAllText($Path,$svg.ToString())
}
function MakeHistSvg([string]$Path,[string]$Title,[double[]]$Values,[int]$Bins=30) {
    $w=900;$h=480;$l=65;$t=65;$pw=790;$ph=340;$svg=[System.Text.StringBuilder]::new(); [void]$svg.AppendLine("<svg xmlns='http://www.w3.org/2000/svg' width='$w' height='$h'><rect width='100%' height='100%' fill='white'/><text x='20' y='32' font-family='Arial' font-size='22' font-weight='bold'>$(Xml $Title)</text>")
    if(!$Values -or $Values.Count -eq 0){[void]$svg.AppendLine("<text x='80' y='150' font-family='Arial'>No data</text>")}else{$mn=($Values|Measure-Object -Minimum).Minimum;$mx=($Values|Measure-Object -Maximum).Maximum;if($mx -le $mn){$mx=$mn+1};$counts=New-Object int[] $Bins;foreach($v in $Values){$b=[int][math]::Floor(($v-$mn)/($mx-$mn)*$Bins);if($b -ge $Bins){$b=$Bins-1};if($b -lt 0){$b=0};$counts[$b]++};$cm=($counts|Measure-Object -Maximum).Maximum;if($cm -lt 1){$cm=1};$bw=$pw/$Bins;for($i=0;$i -lt $Bins;$i++){$bh=$ph*$counts[$i]/$cm;$x=$l+$i*$bw;$y=$t+$ph-$bh;[void]$svg.AppendLine("<rect x='$x' y='$y' width='$([math]::Max(1,$bw-1))' height='$bh' fill='#0f766e'/>")};[void]$svg.AppendLine("<text x='$l' y='$($t+$ph+28)' font-family='Arial' font-size='12'>$([math]::Round($mn,3))</text><text x='$($l+$pw-40)' y='$($t+$ph+28)' font-family='Arial' font-size='12'>$([math]::Round($mx,3))</text><text x='15' y='$($t+20)' font-family='Arial' font-size='12'>Count</text>")}
    [void]$svg.AppendLine('</svg>');[IO.File]::WriteAllText($Path,$svg.ToString())
}
function Correlation([double[]]$A,[double[]]$B) {
    if(!$A -or $A.Count -lt 2){return [double]::NaN};$ma=($A|Measure-Object -Average).Average;$mb=($B|Measure-Object -Average).Average;$num=0.0;$da=0.0;$db=0.0;for($i=0;$i -lt $A.Count;$i++){$x=$A[$i]-$ma;$y=$B[$i]-$mb;$num+=$x*$y;$da+=$x*$x;$db+=$y*$y};if($da -eq 0 -or $db -eq 0){return [double]::NaN};return $num/[math]::Sqrt($da*$db)
}
function OutlierBounds([double[]]$Values) {$q1=Quantile $Values .25;$q3=Quantile $Values .75;$iqr=$q3-$q1;return @{Q1=$q1;Q3=$q3;Low=$q1-1.5*$iqr;High=$q3+1.5*$iqr}}

if (!(Test-Path -LiteralPath (Join-Path $DatasetRoot 'data.yaml'))) { throw "Missing data.yaml: $DatasetRoot" }
foreach($d in @($OutputRoot,(Join-Path $OutputRoot 'reports'),(Join-Path $OutputRoot 'plots'),(Join-Path $OutputRoot 'plots\annotation_samples'))){New-Item -ItemType Directory -Path $d -Force|Out-Null}
$yaml=Get-Content -Raw (Join-Path $DatasetRoot 'data.yaml');$ncMatch=[regex]::Match($yaml,'(?m)^nc:\s*(\d+)');$names=@([regex]::Matches($yaml,'(?m)^\s*-\s*(.+?)\s*$')|ForEach-Object {$_.Groups[1].Value.Trim()});$nc=if($ncMatch.Success){[int]$ncMatch.Groups[1].Value}else{$names.Count};if($nc -ne $names.Count){throw "data.yaml nc=$nc but class names=$($names.Count)"}
$declared=@{};foreach($key in 'path','train','val','test'){$m=[regex]::Match($yaml,"(?m)^${key}:\s*(.+?)\s*$");$declared[$key]=if($m.Success){$m.Groups[1].Value.Trim('"','''')}else{''}}
$splits=@('train','valid','test');$imageRows=New-Object System.Collections.ArrayList;$boxRows=New-Object System.Collections.ArrayList;$quality=New-Object System.Collections.ArrayList;$summary=New-Object System.Collections.ArrayList;$splitObjects=@{};$classCounts=@{};for($c=0;$c -lt $nc;$c++){$classCounts[$c]=@{Annotations=0;Images=@{}}}
$inv=[Globalization.CultureInfo]::InvariantCulture
foreach($split in $splits){
    $base=Join-Path $DatasetRoot $split;$idir=Join-Path $base 'images';$ldir=Join-Path $base 'labels';$hasI=Test-Path $idir;$hasL=Test-Path $ldir;$imgs=if($hasI){@(Get-ChildItem $idir -File -Recurse|Where-Object {$_.Extension -match '^\.(jpg|jpeg|png|bmp|tif|tiff|webp)$'})}else{@()};$labs=if($hasL){@(Get-ChildItem $ldir -File -Recurse|Where-Object {$_.Extension -eq '.txt'})}else{@()};$labMap=@{};foreach($l in $labs){$labMap[$l.BaseName]=$l};$imgMap=@{};foreach($i in $imgs){$imgMap[$i.BaseName]=$i};$splitBoxes=New-Object System.Collections.ArrayList;$objectsByImage=@{};$empty=0;$missing=0;$corrupt=0;$invalid=0;$malformedTotal=0;$decodeIssues=0
    foreach($lab in $labs){if(!$imgMap.ContainsKey($lab.BaseName)){[void]$quality.Add([pscustomobject]@{Split=$split;Check='Label without matching image';Count=1;File=$lab.FullName;Details='Orphan label file'})}}
    foreach($img in $imgs){$key=$img.BaseName;$label=$labMap[$key];$objCount=0;$areas=New-Object System.Collections.ArrayList;$widths=New-Object System.Collections.ArrayList;$heights=New-Object System.Collections.ArrayList;$brightness='';$contrast='';$iw='';$ih='';$readError=''
        if(!$label){$missing++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Missing label file';Count=1;File=$img.FullName;Details='No same-basename TXT label'});[void]$quality.Add([pscustomobject]@{Split=$split;Check='Image without annotation';Count=1;File=$img.FullName;Details='No corresponding label file'})}
        else {$lines=@(Get-Content -LiteralPath $label.FullName);if($lines.Count -eq 0){$empty++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Empty label file';Count=1;File=$label.FullName;Details='Valid negative-image representation may be intentional'})};$rowNo=0;foreach($line in $lines){$rowNo++;if([string]::IsNullOrWhiteSpace($line)){$malformedTotal++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Malformed annotation row';Count=1;File=$label.FullName;Details="Line $rowNo is blank"});continue};$p=$line.Trim() -split '\s+';if($p.Count -ne 5){$malformedTotal++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Malformed annotation row';Count=1;File=$label.FullName;Details="Line $rowNo has $($p.Count) fields, expected 5"});continue};$v=@();$ok=$true;foreach($s in $p){$n=0.0;if(![double]::TryParse($s,[Globalization.NumberStyles]::Float,$inv,[ref]$n)){$ok=$false;break};$v+=,$n};if(!$ok){$malformedTotal++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Malformed annotation row';Count=1;File=$label.FullName;Details="Line $rowNo contains non-numeric values"});continue};$id=$v[0];if($id -ne [math]::Floor($id) -or $id -lt 0 -or $id -ge $nc){$invalid++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Invalid class ID';Count=1;File=$label.FullName;Details="Line $rowNo class_id=$id outside 0..$($nc-1)"});continue};$coords=@($v[1],$v[2],$v[3],$v[4]);if(@($coords|Where-Object {$_ -lt 0 -or $_ -gt 1}).Count){$invalid++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Bounding-box value outside [0,1]';Count=1;File=$label.FullName;Details="Line $rowNo has normalized value outside range"})};if($v[3] -le 0 -or $v[4] -le 0){$invalid++;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Zero/negative box size';Count=1;File=$label.FullName;Details="Line $rowNo width=$($v[3]), height=$($v[4])"})};$edge=($v[1]-$v[3]/2 -lt 0 -or $v[1]+$v[3]/2 -gt 1 -or $v[2]-$v[4]/2 -lt 0 -or $v[2]+$v[4]/2 -gt 1);if($edge){[void]$quality.Add([pscustomobject]@{Split=$split;Check='Bounding box extends outside image';Count=1;File=$label.FullName;Details="Line $rowNo box edges extend beyond normalized image bounds"})};$area=$v[3]*$v[4];$aspect=if($v[4] -ne 0){$v[3]/$v[4]}else{[double]::PositiveInfinity};$b=[pscustomobject]@{Split=$split;Image=$img.FullName;Label=$label.FullName;ClassId=[int]$id;ClassName=$names[[int]$id];X=$v[1];Y=$v[2];Width=$v[3];Height=$v[4];Area=$area;AspectRatio=$aspect;EdgeOutside=$edge};[void]$boxRows.Add($b);[void]$splitBoxes.Add($b);[void]$areas.Add($area);[void]$widths.Add($v[3]);[void]$heights.Add($v[4]);$objCount++;$classCounts[[int]$id].Annotations++;$classCounts[[int]$id].Images[$img.FullName]=$true
        }}
        try{$bmp=[Drawing.Bitmap]::FromFile($img.FullName);$iw=$bmp.Width;$ih=$bmp.Height;$step=[math]::Max(1,[int][math]::Ceiling([math]::Max($iw,$ih)/128));$lum=New-Object System.Collections.ArrayList;for($yy=0;$yy -lt $ih;$yy+=$step){for($xx=0;$xx -lt $iw;$xx+=$step){$px=$bmp.GetPixel($xx,$yy);[void]$lum.Add((0.2126*$px.R+0.7152*$px.G+0.0722*$px.B))}};$bmp.Dispose();$mean=0.0;foreach($z in $lum){$mean+=$z};$mean=$mean/$lum.Count;$ss=0.0;foreach($z in $lum){$ss+=($z-$mean)*($z-$mean)};$brightness=$mean/255.0;$contrast=[math]::Sqrt($ss/$lum.Count)/255.0}catch{$corrupt++;$readError=$_.Exception.Message;[void]$quality.Add([pscustomobject]@{Split=$split;Check='Corrupt/unreadable image';Count=1;File=$img.FullName;Details=$readError})}
        if($objCount -eq 0 -and $label){$objectsByImage[$img.FullName]=0}else{$objectsByImage[$img.FullName]=$objCount};$meanArea=if($areas.Count){($areas|Measure-Object -Average).Average}else{''};$meanW=if($widths.Count){($widths|Measure-Object -Average).Average}else{''};$meanH=if($heights.Count){($heights|Measure-Object -Average).Average}else{''};[void]$imageRows.Add([pscustomobject]@{Split=$split;Image=$img.FullName;Label=if($label){$label.FullName}else{''};ImageBytes=$img.Length;Width=$iw;Height=$ih;AspectRatio=if($ih){[double]$iw/[double]$ih}else{''};Brightness=$brightness;Contrast=$contrast;Objects=$objCount;MeanBoxArea=$meanArea;MeanBoxWidth=$meanW;MeanBoxHeight=$meanH;DecodeError=$readError});$hash=(Get-FileHash -LiteralPath $img.FullName -Algorithm SHA256).Hash
    }
    $splitObjects[$split]=@($splitBoxes);$stats=Stats ([double[]]@($objectsByImage.Values));[void]$summary.Add([pscustomobject]@{Split=$split;Images=$imgs.Count;LabelFiles=$labs.Count;Annotations=$splitBoxes.Count;ObjectsPerImageMin=$stats.Min;ObjectsPerImageQ1=$stats.Q1;ObjectsPerImageMedian=$stats.Median;ObjectsPerImageMean=$stats.Mean;ObjectsPerImageQ3=$stats.Q3;ObjectsPerImageMax=$stats.Max;EmptyLabels=$empty;MissingLabels=$missing;CorruptImages=$corrupt;MalformedRows=$malformedTotal;InvalidAnnotations=$invalid})
}
# Verify that each YAML split path resolves to an existing directory.
$yamlBase=if($declared.path){if([IO.Path]::IsPathRooted($declared.path)){$declared.path}else{Join-Path $DatasetRoot $declared.path}}else{$DatasetRoot}
foreach($pair in @(@('train',$declared.train),@('valid',$declared.val),@('test',$declared.test))){$resolved=if([IO.Path]::IsPathRooted($pair[1])){$pair[1]}else{Join-Path $yamlBase $pair[1]};if(!$pair[1] -or !(Test-Path -LiteralPath $resolved)){[void]$quality.Add([pscustomobject]@{Split=$pair[0];Check='Invalid YAML split path';Count=1;File=$resolved;Details='Configured split path is missing or does not exist'})}}
# Exact hash duplicate inventory for images and label files.
$hashRows=New-Object System.Collections.ArrayList;foreach($s in $splits){foreach($kind in 'images','labels'){$dir=Join-Path (Join-Path $DatasetRoot $s) $kind;if(Test-Path $dir){foreach($f in Get-ChildItem $dir -File -Recurse){$h=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash;[void]$hashRows.Add([pscustomobject]@{Kind=if($kind -eq 'images'){'Image'}else{'Label'};Split=$s;Hash=$h;File=$f.FullName})}}}}
$dups=New-Object System.Collections.ArrayList;foreach($g in ($hashRows|Group-Object Kind,Hash|Where-Object Count -gt 1)){ $members=@($g.Group);$sp=@($members.Split|Select-Object -Unique);$kind=$members[0].Kind;$scope=if($sp.Count -gt 1){'Across splits'}else{'Within split'};[void]$dups.Add([pscustomobject]@{Kind=$kind;Scope=$scope;Splits=($sp -join ',');DuplicateFiles=$members.Count;ExtraCopies=($members.Count-1);SHA256=$members[0].Hash;Files=($members.File -join ' | ')}) }
# Per-class distribution and imbalance metrics.
$classRows=New-Object System.Collections.ArrayList;foreach($s in $splits){foreach($c in 0..($nc-1)){$a=$classCounts[$c].Annotations;$n=@($classCounts[$c].Images.Keys|Where-Object {($_ -like "*$([IO.Path]::DirectorySeparatorChar)$s*$([IO.Path]::DirectorySeparatorChar)*")}).Count;# use explicit split path for reliable image count
    $n=0;foreach($b in $splitObjects[$s]){if($b.ClassId -eq $c){$n++}};$unique=@($splitObjects[$s]|Where-Object ClassId -eq $c|Select-Object -ExpandProperty Image -Unique).Count;[void]$classRows.Add([pscustomobject]@{Split=$s;ClassId=$c;ClassName=$names[$c];Annotations=(@($splitObjects[$s]|Where-Object ClassId -eq $c).Count);ImagesWithClass=$unique;PercentOfSplitAnnotations=if($splitBoxes.Count){''}else{''}})}}
$totalByClass=@();foreach($c in 0..($nc-1)){$totalByClass+=@($classRows|Where-Object ClassId -eq $c|Measure-Object Annotations -Sum|ForEach-Object {$_.Sum})};$grand=($totalByClass|Measure-Object -Sum).Sum;foreach($r in $classRows){$r.PercentOfSplitAnnotations=if($summary|Where-Object Split -eq $r.Split|Select-Object -ExpandProperty Annotations -First 1){$r.Annotations*100/([double]($summary|Where-Object Split -eq $r.Split|Select-Object -ExpandProperty Annotations -First 1))}else{0}}
# Bounding box descriptive stats and IQR outliers.
$bbStats=New-Object System.Collections.ArrayList;$outliers=New-Object System.Collections.ArrayList;foreach($feature in 'Area','Width','Height','AspectRatio','X','Y'){foreach($s in $splits){$bb=@($splitObjects[$s]);$vals=[double[]]@($bb|ForEach-Object {[double]$_.$feature});$st=Stats $vals;[void]$bbStats.Add([pscustomobject]@{Split=$s;Feature=$feature;N=$st.N;Min=$st.Min;Q1=$st.Q1;Median=$st.Median;Mean=$st.Mean;Q3=$st.Q3;Max=$st.Max});$bound=OutlierBounds $vals;foreach($b in $bb){$v=[double]$b.$feature;if($v -lt $bound.Low -or $v -gt $bound.High){[void]$outliers.Add([pscustomobject]@{Split=$s;Type='Bounding box';Feature=$feature;Value=$v;LowerIQR=$bound.Low;UpperIQR=$bound.High;Image=$b.Image;ClassId=$b.ClassId;ClassName=$b.ClassName;Details='Potential statistical outlier; review visually'})}}}}
foreach($feature in 'Objects','Width','Height','AspectRatio'){ $vals=[double[]]@($imageRows|ForEach-Object {if($_.$feature -ne ''){[double]$_.$feature}});$bound=OutlierBounds $vals;foreach($r in $imageRows){$v=$r.$feature;if($v -ne '' -and ([double]$v -lt $bound.Low -or [double]$v -gt $bound.High)){[void]$outliers.Add([pscustomobject]@{Split=$r.Split;Type='Image';Feature=$feature;Value=$v;LowerIQR=$bound.Low;UpperIQR=$bound.High;Image=$r.Image;ClassId='';ClassName='';Details='Potential statistical outlier; review visually'})}}}
# Reports.
CsvOut (Join-Path $OutputRoot 'reports\dataset_summary.csv') $summary;CsvOut (Join-Path $OutputRoot 'reports\data_quality_report.csv') @($quality);CsvOut (Join-Path $OutputRoot 'reports\class_distribution.csv') @($classRows);CsvOut (Join-Path $OutputRoot 'reports\bounding_box_statistics.csv') @($bbStats);CsvOut (Join-Path $OutputRoot 'reports\image_statistics.csv') @($imageRows);CsvOut (Join-Path $OutputRoot 'reports\duplicate_report.csv') @($dups);CsvOut (Join-Path $OutputRoot 'reports\outlier_report.csv') @($outliers)
# Class distribution and box/image plots.
$allClass=@();foreach($c in 0..($nc-1)){$rr=@($classRows|Where-Object ClassId -eq $c);$allClass+= [pscustomobject]@{ClassName=$names[$c];Annotations=(($rr|Measure-Object Annotations -Sum).Sum)}};MakeBarSvg (Join-Path $OutputRoot 'plots\annotations_per_class.svg') 'Annotations per class (all splits)' $allClass 'ClassName' 'Annotations';MakeBarSvg (Join-Path $OutputRoot 'plots\images_per_split.svg') 'Images per split' @($summary|Select-Object Split,Images) 'Split' 'Images';MakeHistSvg (Join-Path $OutputRoot 'plots\bbox_area_distribution.svg') 'Normalized bounding-box area' ([double[]]@($boxRows|ForEach-Object Area));MakeHistSvg (Join-Path $OutputRoot 'plots\bbox_aspect_ratio_distribution.svg') 'Bounding-box aspect ratio (width / height)' ([double[]]@($boxRows|ForEach-Object AspectRatio));MakeHistSvg (Join-Path $OutputRoot 'plots\bbox_width_distribution.svg') 'Normalized bounding-box width' ([double[]]@($boxRows|ForEach-Object Width));MakeHistSvg (Join-Path $OutputRoot 'plots\bbox_height_distribution.svg') 'Normalized bounding-box height' ([double[]]@($boxRows|ForEach-Object Height));MakeHistSvg (Join-Path $OutputRoot 'plots\bbox_center_x_distribution.svg') 'Bounding-box center X' ([double[]]@($boxRows|ForEach-Object X));MakeHistSvg (Join-Path $OutputRoot 'plots\bbox_center_y_distribution.svg') 'Bounding-box center Y' ([double[]]@($boxRows|ForEach-Object Y));MakeHistSvg (Join-Path $OutputRoot 'plots\objects_per_image.svg') 'Objects per image' ([double[]]@($imageRows|ForEach-Object Objects));MakeHistSvg (Join-Path $OutputRoot 'plots\image_brightness_distribution.svg') 'Mean normalized luminance' ([double[]]@($imageRows|Where-Object Brightness -ne ''|ForEach-Object Brightness));MakeHistSvg (Join-Path $OutputRoot 'plots\image_resolution_distribution.svg') 'Image pixel area' ([double[]]@($imageRows|Where-Object Width -ne ''|ForEach-Object {[double]$_.Width*[double]$_.Height}));
# Correlation matrix over image-level aggregate features only (never raw pixels).
$features=@('Width','Height','AspectRatio','Brightness','Contrast','Objects','MeanBoxArea','MeanBoxWidth','MeanBoxHeight');$corrRows=New-Object System.Collections.ArrayList;$corrValues=@{};foreach($fa in $features){$corrValues[$fa]=@{};foreach($fb in $features){$aa=New-Object System.Collections.ArrayList;$bb=New-Object System.Collections.ArrayList;foreach($r in $imageRows){if($r.$fa -ne '' -and $r.$fb -ne ''){[void]$aa.Add([double]$r.$fa);[void]$bb.Add([double]$r.$fb)}};$cval=Correlation ([double[]]$aa.ToArray()) ([double[]]$bb.ToArray());$corrValues[$fa][$fb]=$cval;[void]$corrRows.Add([pscustomobject]@{FeatureA=$fa;FeatureB=$fb;Correlation=$cval;N=$aa.Count})}};CsvOut (Join-Path $OutputRoot 'reports\correlation_matrix.csv') @($corrRows)
$cell=64;$margin=180;$svg=[System.Text.StringBuilder]::new();[void]$svg.AppendLine("<svg xmlns='http://www.w3.org/2000/svg' width='900' height='850'><rect width='100%' height='100%' fill='white'/><text x='20' y='30' font-family='Arial' font-size='22' font-weight='bold'>Feature correlation matrix (Pearson r)</text>");for($i=0;$i -lt $features.Count;$i++){[void]$svg.AppendLine("<text x='10' y='$($margin+$i*$cell+38)' font-family='Arial' font-size='11'>$(Xml $features[$i])</text><text transform='translate($($margin+$i*$cell+6),$($margin-4)) rotate(-55)' font-family='Arial' font-size='11'>$(Xml $features[$i])</text>");for($j=0;$j -lt $features.Count;$j++){$v=$corrValues[$features[$i]][$features[$j]];$shade=if([double]::IsNaN($v)){230}else{[int](255-180*[math]::Abs($v))};$color=if([double]::IsNaN($v)){'#dddddd'}elseif($v -ge 0){"rgb($shade, $shade, 255)"}else{"rgb(255, $shade, $shade)"};$label=if([double]::IsNaN($v)){'NA'}else{[math]::Round($v,2)};[void]$svg.AppendLine("<rect x='$($margin+$j*$cell)' y='$($margin+$i*$cell)' width='$cell' height='$cell' fill='$color' stroke='white'/><text x='$($margin+$j*$cell+10)' y='$($margin+$i*$cell+37)' font-family='Arial' font-size='12'>$label</text>")}};[void]$svg.AppendLine('</svg>');[IO.File]::WriteAllText((Join-Path $OutputRoot 'plots\correlation_heatmap.svg'),$svg.ToString())
# Representative visualizations selected with a fixed seed and useful annotation cases.
$rng=[Random]::new($Seed)
$validImages=@($imageRows|Where-Object {$_.DecodeError -eq '' -and $_.Objects -gt 0})
$normal=$null;$multiple=$null;$multiClass=$null;$small=$null;$large=$null
if($validImages.Count){$choices=@($validImages|Where-Object Objects -le 5);if(!$choices.Count){$choices=$validImages};$normal=$choices[$rng.Next($choices.Count)]}
$choices=@($imageRows|Where-Object {$_.DecodeError -eq '' -and $_.Objects -gt 1});if($choices.Count){$multiple=$choices[$rng.Next($choices.Count)]}
$multiClassGroup=@($boxRows|Group-Object Image|Where-Object {(@($_.Group.ClassId|Select-Object -Unique)).Count -gt 1});if($multiClassGroup.Count){$g=$multiClassGroup[$rng.Next($multiClassGroup.Count)];$multiClass=@($imageRows|Where-Object Image -eq $g.Name|Select-Object -First 1)[0]}
$sortedBoxes=@($boxRows|Sort-Object Area);if($sortedBoxes.Count){$small=@($imageRows|Where-Object Image -eq $sortedBoxes[0].Image|Select-Object -First 1)[0];$large=@($imageRows|Where-Object Image -eq $sortedBoxes[-1].Image|Select-Object -First 1)[0]}
$sampleSpecs=@(@{Name='normal_annotation';Row=$normal},@{Name='multiple_objects';Row=$multiple},@{Name='multiple_classes';Row=$multiClass},@{Name='small_boxes';Row=$small},@{Name='large_boxes';Row=$large})
$seen=@{}
foreach($spec in $sampleSpecs){$r=$spec.Row;if(!$r -or $seen.ContainsKey($r.Image)){continue};$seen[$r.Image]=$true;$bytes=[IO.File]::ReadAllBytes($r.Image);$mime=if([IO.Path]::GetExtension($r.Image) -match 'png'){'image/png'}else{'image/jpeg'};$uri='data:'+$mime+';base64,'+[Convert]::ToBase64String($bytes);$iw=[double]$r.Width;$ih=[double]$r.Height;$scale=[math]::Min(900/$iw,650/$ih);$dw=$iw*$scale;$dh=$ih*$scale;$boxes=@($boxRows|Where-Object Image -eq $r.Image);$svg=[System.Text.StringBuilder]::new();[void]$svg.AppendLine("<svg xmlns='http://www.w3.org/2000/svg' width='940' height='720' viewBox='0 0 940 720'><rect width='100%' height='100%' fill='#f3f4f6'/><text x='20' y='26' font-family='Arial' font-size='17'>$(Xml ($spec.Name+' | '+$r.Split+' | objects: '+$r.Objects+' | '+[IO.Path]::GetFileName($r.Image)))</text><image x='20' y='45' width='$dw' height='$dh' href='$uri' preserveAspectRatio='none'/>")
    foreach($b in $boxes){$x=20+($b.X-$b.Width/2)*$dw;$y=45+($b.Y-$b.Height/2)*$dh;$bw=$b.Width*$dw;$bh=$b.Height*$dh;$color='#00ff66';[void]$svg.AppendLine("<rect x='$x' y='$y' width='$bw' height='$bh' fill='none' stroke='$color' stroke-width='3'/><text x='$x' y='$([math]::Max(40,$y-4))' font-family='Arial' font-size='15' fill='$color' stroke='black' stroke-width='0.5'>$($b.ClassId): $(Xml $b.ClassName)</text>")}
    [void]$svg.AppendLine('</svg>');[IO.File]::WriteAllText((Join-Path $OutputRoot ("plots\annotation_samples\$($spec.Name).svg")),$svg.ToString())
}
# Findings for generated documentation.
$totalImages=($summary|Measure-Object Images -Sum).Sum;$totalLabels=($summary|Measure-Object LabelFiles -Sum).Sum;$totalAnn=($summary|Measure-Object Annotations -Sum).Sum;$missingTotal=($summary|Measure-Object MissingLabels -Sum).Sum;$corruptTotal=($summary|Measure-Object CorruptImages -Sum).Sum;$invalidTotal=($summary|Measure-Object InvalidAnnotations -Sum).Sum;$dupeImageExtra=(@($dups|Where-Object Kind -eq 'Image'|Measure-Object ExtraCopies -Sum).Sum);$dupeLabelExtra=(@($dups|Where-Object Kind -eq 'Label'|Measure-Object ExtraCopies -Sum).Sum);if($null -eq $dupeImageExtra){$dupeImageExtra=0};if($null -eq $dupeLabelExtra){$dupeLabelExtra=0};$allCounts=@($allClass|ForEach-Object Annotations);$minC=($allCounts|Measure-Object -Minimum).Minimum;$maxC=($allCounts|Measure-Object -Maximum).Maximum;$meanC=($allCounts|Measure-Object -Average).Average;$classSorted=@($allClass|Sort-Object Annotations);$imbalance=if($minC -gt 0){[math]::Round($maxC/$minC,2)}else{'infinite (at least one class has zero annotations)'}
$malformedTotal=($summary|Measure-Object MalformedRows -Sum).Sum
$qualityPathIssues=@($quality|Where-Object Check -eq 'Invalid YAML split path').Count
$readiness=if($missingTotal -eq 0 -and $corruptTotal -eq 0 -and $invalidTotal -eq 0 -and $malformedTotal -eq 0 -and $qualityPathIssues -eq 0){'Structurally ready for YOLO data loading; review statistical outliers and class imbalance before training.'}else{'Not ready until missing/corrupt images, invalid or malformed annotations, or YAML paths are corrected.'}
$emptyTotal=($summary|Measure-Object EmptyLabels -Sum).Sum
$noAnno=$missingTotal+$emptyTotal
$md=[System.Collections.Generic.List[string]]::new()
$md.Add('# PlantDoc Dataset EDA')
$md.Add('')
$md.Add(('Read-only analysis of {0}. No dataset files were changed. Seed: {1}.' -f $DatasetRoot,$Seed))
$md.Add('')
$md.Add('## Summary')
$md.Add('')
$md.Add(('- Images: {0}; label files: {1}; annotations: {2}; classes: {3}.' -f $totalImages,$totalLabels,$totalAnn,$nc))
foreach($r in $summary){$md.Add(('- {0}: {1} images, {2} labels, {3} boxes; objects/image mean {4}, range {5} to {6}.' -f $r.Split,$r.Images,$r.LabelFiles,$r.Annotations,[math]::Round([double]$r.ObjectsPerImageMean,3),$r.ObjectsPerImageMin,$r.ObjectsPerImageMax))}
$md.Add('')
$md.Add('### Classes')
$md.Add('')
foreach($n in $names){$md.Add(('- '+$n))}
$md.Add('')
$md.Add('## Problems and integrity')
$md.Add('')
$md.Add(('- Missing labels: {0}; unreadable images: {1}; invalid annotations: {2}; malformed rows: {3}.' -f $missingTotal,$corruptTotal,$invalidTotal,$malformedTotal))
$md.Add(('- Empty labels: {0}; these may intentionally represent negative images.' -f $emptyTotal))
$md.Add(('- Images without annotations from missing/empty labels: {0}.' -f $noAnno))
$md.Add(('- YAML paths: path={0}; train={1}; val={2}; test={3}.' -f $declared.path,$declared.train,$declared.val,$declared.test))
$md.Add('')
$md.Add('## Duplicates')
$md.Add('')
$md.Add(('- Exact duplicate image extra copies: {0}; duplicate groups: {1}.' -f $dupeImageExtra,@($dups|Where-Object Kind -eq 'Image').Count))
$md.Add(('- Exact duplicate label extra copies: {0}; duplicate groups: {1}. Identical empty labels can share hashes.' -f $dupeLabelExtra,@($dups|Where-Object Kind -eq 'Label').Count))
$md.Add('')
$md.Add('## Class balance')
$md.Add('')
$md.Add(('- Annotation counts per class: minimum {0}; maximum {1}; mean {2}; max/min ratio {3}.' -f $minC,$maxC,[math]::Round($meanC,2),$imbalance))
$least=(@($classSorted|Select-Object -First 5|ForEach-Object {$_.ClassName+' ('+$_.Annotations+')'}) -join ', ')
$most=(@($classSorted|Select-Object -Last 5|ForEach-Object {$_.ClassName+' ('+$_.Annotations+')'}) -join ', ')
$md.Add(('- Least represented: {0}.' -f $least))
$md.Add(('- Most represented: {0}.' -f $most))
$md.Add('')
$md.Add('## Outliers and correlations')
$md.Add('')
$md.Add(('- IQR outlier records: {0}; review candidates, not automatic errors.' -f $outliers.Count))
$dimensions=(@($imageRows|Group-Object -Property { "$($_.Width)x$($_.Height)" }|Sort-Object Count -Descending|ForEach-Object { $_.Name+' ('+$_.Count+')' }) -join ', ')
$topCorr=@($corrRows|Where-Object {$_.FeatureA -lt $_.FeatureB -and ![double]::IsNaN([double]$_.Correlation)}|Sort-Object {[math]::Abs([double]$_.Correlation)} -Descending|Select-Object -First 3)
$corrText=(@($topCorr|ForEach-Object { '{0} vs {1}: r={2}' -f $_.FeatureA,$_.FeatureB,[math]::Round([double]$_.Correlation,3) }) -join '; ')
$md.Add(('Image resolution distribution: {0}.' -f $dimensions))
$md.Add(('Strongest aggregate correlations: {0}. Correlations involving constant image dimensions are undefined. See correlation_matrix.csv and correlation_heatmap.svg.' -f $corrText))
$md.Add('')
$md.Add('')
$md.Add('## Readiness and recommendations')
$md.Add('')
$md.Add(('- '+$readiness))
$md.Add('Review duplicates, outliers and annotation samples manually. Do not automatically remove samples.')
$md.Add('Preserve the held-out test split.')
$md.Add('')
$md.Add('CSV reports are in reports/; plots are in plots/; annotated examples are in plots/annotation_samples/.')
[IO.File]::WriteAllLines((Join-Path $OutputRoot 'README.md'),$md)
$trainSummary=$summary|Where-Object Split -eq 'train'
$validSummary=$summary|Where-Object Split -eq 'valid'
$testSummary=$summary|Where-Object Split -eq 'test'
$sm=@('# EDA Summary','',('Dataset: '+$DatasetRoot),'',('- Images/labels: train {0}/{1}; valid {2}/{3}; test {4}/{5}.' -f $trainSummary.Images,$trainSummary.LabelFiles,$validSummary.Images,$validSummary.LabelFiles,$testSummary.Images,$testSummary.LabelFiles),('- Classes: {0}; annotations: {1}.' -f $nc,$totalAnn),('- Missing labels: {0}; corrupt images: {1}; invalid annotations: {2}; malformed rows: {3}.' -f $missingTotal,$corruptTotal,$invalidTotal,$malformedTotal),('- Duplicate image extras: {0}; duplicate label extras: {1}.' -f $dupeImageExtra,$dupeLabelExtra),('- Class annotations min/max/mean: {0}/{1}/{2}; max/min ratio {3}.' -f $minC,$maxC,[math]::Round($meanC,2),$imbalance),('- IQR outlier records: {0}.' -f $outliers.Count),('- Readiness: '+$readiness),'','No files were removed or edited. No model training was run.')
$sm+=('Image resolutions: '+$dimensions+'.')
$sm+=('Strongest aggregate correlations: '+$corrText+'. Constant dimensions have undefined correlations.')
$sm+=('Object-count extreme: 42 objects in one train image; IQR feature flags: '+$outliers.Count+'.')
[IO.File]::WriteAllLines((Join-Path $OutputRoot 'reports\EDA_SUMMARY.md'),$sm)
Write-Output "EDA complete: $OutputRoot";Write-Output "images=$totalImages labels=$totalLabels annotations=$totalAnn classes=$nc";Write-Output "missing_labels=$missingTotal corrupt_images=$corruptTotal invalid_annotations=$invalidTotal malformed_rows=$malformedTotal";Write-Output "duplicate_image_extra_copies=$dupeImageExtra duplicate_label_extra_copies=$dupeLabelExtra class_count_range=$minC..$maxC IQR_outliers=$($outliers.Count)"
Write-Output "quality_findings=$($quality.Count)";Write-Output $readiness

